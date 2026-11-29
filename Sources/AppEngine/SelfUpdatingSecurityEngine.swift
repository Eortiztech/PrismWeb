// SPDX-License-Identifier: MIT

import CoreC
import Foundation
import Network

/// Persistent User-Agent & Content-Blocker manifest stored atomically in `Application Support/PrismWeb/ua_manifest.json`.
public struct UAManifest: Codable, Equatable, Sendable {
    public var safariMajor: UInt32
    public var chromeMajor: UInt32
    public var selectedMode: BrowserProfileMode
    public var lastSyncedAt: Date?
    public var rulesVersion: String
    public var ruleCount: Int

    public init(
        safariMajor: UInt32 = 27,
        chromeMajor: UInt32 = 158,
        selectedMode: BrowserProfileMode = .safariMacOS,
        lastSyncedAt: Date? = nil,
        rulesVersion: String = "2026.11-baseline",
        ruleCount: Int = 10
    ) {
        self.safariMajor = safariMajor
        self.chromeMajor = chromeMajor
        self.selectedMode = selectedMode
        self.lastSyncedAt = lastSyncedAt
        self.rulesVersion = rulesVersion
        self.ruleCount = ruleCount
    }

    public func resolvedMajor(for mode: BrowserProfileMode, now: Date = Date()) -> UInt32 {
        let overrideMajor = (mode == .chromeMacOS) ? chromeMajor : safariMajor
        return pw_resolve_ua_major_version(
            pw_ua_mode_t(rawValue: mode.rawValue),
            Int64(now.timeIntervalSince1970),
            overrideMajor
        )
    }

    public func resolvedUserAgent(for mode: BrowserProfileMode? = nil, now: Date = Date()) -> String {
        let effective = mode ?? selectedMode
        let overrideMajor = (effective == .chromeMacOS) ? chromeMajor : safariMajor
        var buf = [CChar](repeating: 0, count: 256)
        let n = pw_build_current_user_agent(
            pw_ua_mode_t(rawValue: effective.rawValue),
            Int64(now.timeIntervalSince1970),
            overrideMajor,
            &buf,
            buf.count
        )
        guard n > 0 else {
            return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.0 Safari/605.1.15"
        }
        return String(decoding: buf.prefix(n).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    public static func selectMode(forHost host: String, sessionSalt: UInt64) -> BrowserProfileMode {
        let bytes = Array(host.utf8)
        let cMode = bytes.withUnsafeBufferPointer { buf in
            pw_select_ua_mode_for_host(
                buf.baseAddress?.withMemoryRebound(to: CChar.self, capacity: buf.count) { $0 },
                buf.count,
                sessionSalt
            )
        }
        return BrowserProfileMode(rawValue: cMode.rawValue) ?? .safariMacOS
    }
}

public struct SecuritySyncSnapshot: Equatable, Sendable {
    public let manifest: UAManifest
    public let rulesJSON: String
    public let didUpdateFromRemote: Bool
    public let statusMessage: String

    public init(manifest: UAManifest, rulesJSON: String, didUpdateFromRemote: Bool, statusMessage: String) {
        self.manifest = manifest
        self.rulesJSON = rulesJSON
        self.didUpdateFromRemote = didUpdateFromRemote
        self.statusMessage = statusMessage
    }
}

private struct RemoteSecurityFeedPayload: Decodable {
    let safariMajor: UInt32?
    let chromeMajor: UInt32?
    let rulesVersion: String?
    let extraBlockedDomains: [String]?
    let versions: [ChromiumVersionEntry]?

    struct ChromiumVersionEntry: Decodable {
        let version: String
    }
}

public protocol SecurityFeedTransport: Sendable {
    func fetchJSON(from url: URL, proxyConfiguration: ProxyConfiguration?) async throws -> Data
}

public struct EphemeralURLSessionSecurityTransport: SecurityFeedTransport {
    public init() {}

    public func fetchJSON(from url: URL, proxyConfiguration: ProxyConfiguration?) async throws -> Data {
        let cfg = URLSessionConfiguration.ephemeral
        if let proxyConfiguration {
            cfg.proxyConfigurations = [proxyConfiguration]
        }
        cfg.httpShouldSetCookies = false
        cfg.httpCookieAcceptPolicy = .never
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 15

        let session = URLSession(configuration: cfg)
        defer { session.invalidateAndCancel() }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200 ... 299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }
}

/// Offline-first, atomic self-updating User-Agent & Content-Blocker ruleset actor.
/// Respects Fail-Closed proxy routing whenever a proxy profile is enabled.
public actor SelfUpdatingSecurityEngine {
    public static let defaultVersionFeedURL = URL(
        string: "https://versionhistory.googleapis.com/v1/chrome/platforms/mac/channels/stable/versions?pageSize=1"
    )!

    private let baselineRulesJSON: String
    private let rulesCacheURL: URL
    private let manifestCacheURL: URL
    private let feedURL: URL
    private let transport: any SecurityFeedTransport

    private var cachedManifest: UAManifest
    private var cachedRulesJSON: String

    public init(
        baselineRulesJSON: String,
        cacheDirectory: URL? = nil,
        feedURL: URL = SelfUpdatingSecurityEngine.defaultVersionFeedURL,
        transport: any SecurityFeedTransport = EphemeralURLSessionSecurityTransport()
    ) {
        self.baselineRulesJSON = baselineRulesJSON
        let baseDir: URL
        if let cacheDirectory {
            baseDir = cacheDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            baseDir = appSupport.appendingPathComponent("PrismWeb", isDirectory: true)
        }
        self.rulesCacheURL = baseDir.appendingPathComponent("shield_rules.json", isDirectory: false)
        self.manifestCacheURL = baseDir.appendingPathComponent("ua_manifest.json", isDirectory: false)
        self.feedURL = feedURL
        self.transport = transport

        let now = Int64(Date().timeIntervalSince1970)
        let baselineCount = Self.validateContentBlockerRulesJSON(Data(baselineRulesJSON.utf8))?.count ?? 10
        self.cachedManifest = UAManifest(
            safariMajor: pw_resolve_ua_major_version(PW_UA_SAFARI_MACOS, now, 0),
            chromeMajor: pw_resolve_ua_major_version(PW_UA_CHROME_MACOS, now, 0),
            selectedMode: .safariMacOS,
            lastSyncedAt: nil,
            rulesVersion: "2026.11-baseline",
            ruleCount: baselineCount
        )
        self.cachedRulesJSON = baselineRulesJSON
    }

    public func loadCachedOrBaseline(now: Date = Date()) -> SecuritySyncSnapshot {
        let epoch = Int64(now.timeIntervalSince1970)
        if let data = try? Data(contentsOf: rulesCacheURL),
           let validated = Self.validateContentBlockerRulesJSON(data) {
            cachedRulesJSON = validated.json
            cachedManifest.ruleCount = validated.count
        } else {
            cachedRulesJSON = baselineRulesJSON
            cachedManifest.ruleCount = Self.validateContentBlockerRulesJSON(Data(baselineRulesJSON.utf8))?.count ?? 10
            writeAtomic(Data(cachedRulesJSON.utf8), to: rulesCacheURL)
        }

        if let mData = try? Data(contentsOf: manifestCacheURL),
           var loaded = try? JSONDecoder().decode(UAManifest.self, from: mData) {
            loaded.safariMajor = pw_resolve_ua_major_version(PW_UA_SAFARI_MACOS, epoch, loaded.safariMajor)
            loaded.chromeMajor = pw_resolve_ua_major_version(PW_UA_CHROME_MACOS, epoch, loaded.chromeMajor)
            loaded.ruleCount = Self.validateContentBlockerRulesJSON(Data(cachedRulesJSON.utf8))?.count ?? loaded.ruleCount
            cachedManifest = loaded
        } else {
            cachedManifest.safariMajor = pw_resolve_ua_major_version(PW_UA_SAFARI_MACOS, epoch, 0)
            cachedManifest.chromeMajor = pw_resolve_ua_major_version(PW_UA_CHROME_MACOS, epoch, 0)
            persistManifest()
        }

        return SecuritySyncSnapshot(
            manifest: cachedManifest,
            rulesJSON: cachedRulesJSON,
            didUpdateFromRemote: false,
            statusMessage: "Local shield cache active (\(cachedManifest.ruleCount) rules)"
        )
    }

    public func setSelectedProfileMode(_ mode: BrowserProfileMode, now: Date = Date()) -> UAManifest {
        let epoch = Int64(now.timeIntervalSince1970)
        cachedManifest.selectedMode = mode
        cachedManifest.safariMajor = pw_resolve_ua_major_version(PW_UA_SAFARI_MACOS, epoch, cachedManifest.safariMajor)
        cachedManifest.chromeMajor = pw_resolve_ua_major_version(PW_UA_CHROME_MACOS, epoch, cachedManifest.chromeMajor)
        persistManifest()
        return cachedManifest
    }

    /// Synchronizes UA version metadata and optional extra malicious domains.
    /// Enforces Fail-Closed policy if a proxy profile is enabled and inactive.
    public func syncRemoteManifest(
        profile: ProxyProfile?,
        auth: ProxyAuthToken?,
        tunnelStatus: TunnelStatus,
        now: Date = Date()
    ) async -> SecuritySyncSnapshot {
        let epoch = Int64(now.timeIntervalSince1970)
        cachedManifest.safariMajor = pw_resolve_ua_major_version(PW_UA_SAFARI_MACOS, epoch, cachedManifest.safariMajor)
        cachedManifest.chromeMajor = pw_resolve_ua_major_version(PW_UA_CHROME_MACOS, epoch, cachedManifest.chromeMajor)

        let proxyEnabled = profile?.isEnabled ?? false
        guard ProxyTunnelMonitor.evaluateNavigationPolicy(proxyEnabled: proxyEnabled, tunnelStatus: tunnelStatus).isAllowed else {
            return SecuritySyncSnapshot(
                manifest: cachedManifest,
                rulesJSON: cachedRulesJSON,
                didUpdateFromRemote: false,
                statusMessage: "Sync deferred (configured network route inactive)"
            )
        }

        let proxyConfig = profile.flatMap { ProxyTunnelMonitor.makeProxyConfiguration(profile: $0, auth: auth) }
        guard let data = try? await transport.fetchJSON(from: feedURL, proxyConfiguration: proxyConfig),
              let payload = try? JSONDecoder().decode(RemoteSecurityFeedPayload.self, from: data)
        else {
            return SecuritySyncSnapshot(
                manifest: cachedManifest,
                rulesJSON: cachedRulesJSON,
                didUpdateFromRemote: false,
                statusMessage: "Offline baseline active (\(cachedManifest.ruleCount) rules)"
            )
        }

        if let s = payload.safariMajor {
            cachedManifest.safariMajor = pw_resolve_ua_major_version(PW_UA_SAFARI_MACOS, epoch, s)
        }
        if let c = payload.chromeMajor {
            cachedManifest.chromeMajor = pw_resolve_ua_major_version(PW_UA_CHROME_MACOS, epoch, c)
        } else if let firstVer = payload.versions?.first?.version,
                  let majorStr = firstVer.split(separator: ".").first,
                  let major = UInt32(majorStr) {
            cachedManifest.chromeMajor = pw_resolve_ua_major_version(PW_UA_CHROME_MACOS, epoch, major)
        }
        if let ver = payload.rulesVersion, !ver.isEmpty {
            cachedManifest.rulesVersion = ver
        }
        if let extras = payload.extraBlockedDomains, !extras.isEmpty,
           let merged = Self.mergeExtraBlockedDomains(extras, into: baselineRulesJSON),
           let validated = Self.validateContentBlockerRulesJSON(Data(merged.utf8)) {
            cachedRulesJSON = validated.json
            cachedManifest.ruleCount = validated.count
            writeAtomic(Data(cachedRulesJSON.utf8), to: rulesCacheURL)
        }

        cachedManifest.lastSyncedAt = now
        persistManifest()
        return SecuritySyncSnapshot(
            manifest: cachedManifest,
            rulesJSON: cachedRulesJSON,
            didUpdateFromRemote: true,
            statusMessage: "Synced Safari \(cachedManifest.safariMajor) / Chrome \(cachedManifest.chromeMajor) (\(cachedManifest.ruleCount) rules)"
        )
    }

    public nonisolated static func validateContentBlockerRulesJSON(_ data: Data) -> (json: String, count: Int)? {
        guard let text = String(data: data, encoding: .utf8),
              !text.contains("|"),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              !obj.isEmpty
        else { return nil }
        return (text, obj.count)
    }

    private static func mergeExtraBlockedDomains(_ domains: [String], into baseJSON: String) -> String? {
        guard let baseData = baseJSON.data(using: .utf8),
              var rules = try? JSONSerialization.jsonObject(with: baseData) as? [[String: Any]]
        else { return nil }

        let sanitized: [String] = domains.compactMap { raw in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !trimmed.isEmpty, !trimmed.contains("|"), !trimmed.contains("/"),
                  ProxyTunnelMonitor.validateEndpoint(host: trimmed.hasPrefix("*") ? String(trimmed.dropFirst()) : trimmed, port: 443)
            else { return nil }
            return trimmed.hasPrefix("*") ? trimmed : "*\(trimmed)"
        }
        guard !sanitized.isEmpty else { return baseJSON }

        let extraRule: [String: Any] = [
            "trigger": [
                "url-filter": "^https?://",
                "if-domain": sanitized,
                "load-type": ["third-party"]
            ],
            "action": ["type": "block"]
        ]
        rules.append(extraRule)
        guard let out = try? JSONSerialization.data(withJSONObject: rules, options: [.prettyPrinted]) else { return nil }
        return String(data: out, encoding: .utf8)
    }

    private func persistManifest() {
        if let data = try? JSONEncoder().encode(cachedManifest) {
            writeAtomic(data, to: manifestCacheURL)
        }
    }

    private func writeAtomic(_ data: Data, to url: URL) {
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: url, options: [.atomic])
    }
}
