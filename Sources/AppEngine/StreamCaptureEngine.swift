// SPDX-License-Identifier: MIT

@preconcurrency import AVFoundation
import CoreC
import Foundation
import Network

public enum StreamExportError: Error, Sendable, Equatable, LocalizedError {
    case blockedOrInvalidURL(String)
    case proxyRequiredFailClosed
    case manifestFetchFailed
    case exportSessionUnavailable
    case exportCancelled
    case exportFailed(String)

    public var errorDescription: String? {
        switch self {
        case .blockedOrInvalidURL(let url):
            return "Blocked or unsupported stream URL: \(url)"
        case .proxyRequiredFailClosed:
            return "Configured network route is inactive. Export cancelled."
        case .manifestFetchFailed:
            return "Unable to fetch stream manifest over active route."
        case .exportSessionUnavailable:
            return "AVFoundation could not initialize a local MP4 export session."
        case .exportCancelled:
            return "MP4 export cancelled."
        case .exportFailed(let detail):
            return "MP4 export failed: \(detail)"
        }
    }
}

public protocol StreamManifestTransport: Sendable {
    func fetchData(from url: URL, proxyConfiguration: ProxyConfiguration?) async throws -> Data
}

public struct URLSessionStreamManifestTransport: StreamManifestTransport, Sendable {
    public init() {}

    public func fetchData(from url: URL, proxyConfiguration: ProxyConfiguration?) async throws -> Data {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.waitsForConnectivity = false
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 120
        cfg.urlCache = nil
        cfg.httpCookieStorage = nil
        cfg.httpShouldSetCookies = false
        if let proxyConfiguration {
            cfg.proxyConfigurations = [proxyConfiguration]
        }
        let session = URLSession(configuration: cfg)
        defer { session.invalidateAndCancel() }

        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.setValue(UAManifest().resolvedUserAgent(for: .safariMacOS), forHTTPHeaderField: "User-Agent")
        req.setValue("1", forHTTPHeaderField: "Sec-GPC")

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200 ... 299).contains(http.statusCode), !data.isEmpty else {
            throw StreamExportError.manifestFetchFailed
        }
        return data
    }
}

private final class SendableExportBox: @unchecked Sendable {
    let session: AVAssetExportSession
    init(_ session: AVAssetExportSession) { self.session = session }
}

/// Actor-isolated zero-IPC HLS/DASH stream sniffer, C17 variant parser, and local AVFoundation MP4 muxer.
public actor StreamCaptureEngine {
    private let transport: any StreamManifestTransport
    private var streamsByID: [String: DetectedMediaStream] = [:]
    private var activeExport: SendableExportBox?

    public init(transport: any StreamManifestTransport = URLSessionStreamManifestTransport()) {
        self.transport = transport
    }

    public func allStreams() -> [DetectedMediaStream] {
        orderedStreams()
    }

    @discardableResult
    public func clearAll() -> [DetectedMediaStream] {
        streamsByID.removeAll(keepingCapacity: false)
        return []
    }

    public func cancelActiveExport() {
        activeExport?.session.cancelExport()
        activeExport = nil
    }

    public nonisolated static func classifyStreamURL(_ urlString: String, mimeType: String? = nil) -> DetectedStreamKind {
        let uBytes = Array(urlString.utf8)
        let mBytes = Array((mimeType ?? "").utf8)
        let cKind = uBytes.withUnsafeBufferPointer { ub in
            mBytes.withUnsafeBufferPointer { mb in
                pw_classify_stream_url(
                    ub.baseAddress?.withMemoryRebound(to: CChar.self, capacity: ub.count) { $0 },
                    ub.count,
                    mb.baseAddress?.withMemoryRebound(to: CChar.self, capacity: mb.count) { $0 },
                    mb.count
                )
            }
        }
        return DetectedStreamKind(rawValue: Int(cKind.rawValue)) ?? .none
    }

    @discardableResult
    public func ingestCandidate(
        urlString: String,
        mimeType: String? = nil,
        pageTitle: String? = nil,
        contentLengthBytes: Int64? = nil,
        durationSeconds: Double? = nil,
        profile: ProxyProfile? = nil,
        auth: ProxyAuthToken? = nil,
        tunnelStatus: TunnelStatus = .disconnected
    ) async -> [DetectedMediaStream] {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return orderedStreams() }

        let kind = Self.classifyStreamURL(trimmed, mimeType: mimeType)
        guard kind != .none, let url = URL(string: trimmed) else { return orderedStreams() }

        if let existing = streamsByID[trimmed] {
            let bestDuration = durationSeconds ?? existing.durationSeconds
            let bestLength = (contentLengthBytes ?? 0) > 0 ? contentLengthBytes : existing.contentLengthBytes
            if bestDuration != existing.durationSeconds || bestLength != existing.contentLengthBytes {
                let refreshed = existing.variants.map {
                    DetectedStreamVariant(
                        streamURLString: $0.streamURLString,
                        bandwidthBps: $0.bandwidthBps,
                        width: $0.width,
                        height: $0.height,
                        frameRate: $0.frameRate,
                        codecs: $0.codecs,
                        estimatedDurationSeconds: bestDuration ?? $0.estimatedDurationSeconds
                    )
                }
                streamsByID[trimmed] = DetectedMediaStream(
                    urlString: existing.urlString,
                    host: existing.host,
                    title: existing.title,
                    kind: existing.kind,
                    mimeType: existing.mimeType,
                    contentLengthBytes: bestLength,
                    durationSeconds: bestDuration,
                    variants: refreshed,
                    detectedAt: existing.detectedAt
                )
            }
            return orderedStreams()
        }

        var parsedVariants: [DetectedStreamVariant] = []
        var resolvedDuration = durationSeconds

        if kind == .hlsM3U8 {
            let proxyEnabled = profile?.isEnabled ?? false
            if ProxyTunnelMonitor.evaluateNavigationPolicy(proxyEnabled: proxyEnabled, tunnelStatus: tunnelStatus).isAllowed {
                let proxyCfg = profile.flatMap { ProxyTunnelMonitor.makeProxyConfiguration(profile: $0, auth: auth) }
                if let manifestData = try? await transport.fetchData(from: url, proxyConfiguration: proxyCfg),
                   let manifestText = String(data: manifestData, encoding: .utf8) {
                    let directDur = Self.parseMediaPlaylistDuration(manifestText)
                    if directDur > 0 { resolvedDuration = directDur }
                    let provisional = Self.parseMasterPlaylist(manifestText, baseURL: url, estimatedDurationSeconds: resolvedDuration ?? 0)
                    if !provisional.isEmpty {
                        if (resolvedDuration ?? 0) <= 0,
                           let firstURL = URL(string: provisional[0].streamURLString),
                           Self.classifyStreamURL(firstURL.absoluteString) != .none,
                           let vData = try? await transport.fetchData(from: firstURL, proxyConfiguration: proxyCfg),
                           let vText = String(data: vData, encoding: .utf8) {
                            let probed = Self.parseMediaPlaylistDuration(vText)
                            if probed > 0 { resolvedDuration = probed }
                        }
                        parsedVariants = Self.parseMasterPlaylist(manifestText, baseURL: url, estimatedDurationSeconds: resolvedDuration ?? 0)
                    }
                }
            }
        }

        let cleanTitle = (pageTitle?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? url.lastPathComponent
        streamsByID[trimmed] = DetectedMediaStream(
            urlString: trimmed,
            host: url.host?.lowercased(),
            title: cleanTitle,
            kind: kind,
            mimeType: mimeType ?? "",
            contentLengthBytes: (contentLengthBytes ?? 0) > 0 ? contentLengthBytes : nil,
            durationSeconds: resolvedDuration,
            variants: parsedVariants,
            detectedAt: Date()
        )
        return orderedStreams()
    }

    public nonisolated static func parseMasterPlaylist(
        _ manifestText: String,
        baseURL: URL,
        estimatedDurationSeconds: Double = 0
    ) -> [DetectedStreamVariant] {
        var results: [DetectedStreamVariant] = []
        var pending: pw_hls_variant_t?

        for rawLine in manifestText.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            if line.uppercased().hasPrefix("#EXT-X-STREAM-INF:") {
                let bytes = Array(line.utf8)
                var v = pw_hls_variant_t()
                let ok = bytes.withUnsafeBufferPointer { buf in
                    pw_parse_hls_variant_line(
                        buf.baseAddress?.withMemoryRebound(to: CChar.self, capacity: buf.count) { $0 },
                        buf.count,
                        &v
                    )
                }
                pending = ok ? v : nil
                continue
            }
            if line.hasPrefix("#") { continue }
            if let v = pending {
                pending = nil
                guard let resolved = URL(string: line, relativeTo: baseURL)?.absoluteURL else { continue }
                guard Self.classifyStreamURL(resolved.absoluteString) != .none else { continue }
                let codecs = withUnsafeBytes(of: v.codecs) { raw -> String in
                    let zero = raw.firstIndex(of: 0) ?? raw.count
                    return String(decoding: raw.prefix(zero), as: UTF8.self)
                }
                results.append(DetectedStreamVariant(
                    streamURLString: resolved.absoluteString,
                    bandwidthBps: v.bandwidth_bps,
                    width: v.width,
                    height: v.height,
                    frameRate: v.frame_rate,
                    codecs: codecs,
                    estimatedDurationSeconds: estimatedDurationSeconds
                ))
            }
        }
        return results.sorted {
            if $0.height != $1.height { return $0.height > $1.height }
            return $0.bandwidthBps > $1.bandwidthBps
        }
    }

    public nonisolated static func parseMediaPlaylistDuration(_ manifestText: String) -> Double {
        var total = 0.0
        for rawLine in manifestText.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.uppercased().hasPrefix("#EXTINF:") else { continue }
            let body = line.dropFirst(8)
            let numStr = body.split(separator: ",").first.map(String.init) ?? ""
            if let val = Double(numStr.trimmingCharacters(in: .whitespaces)), val > 0 {
                total += val
            }
        }
        return total
    }

    /// Exports a validated remote stream URL to a user-selected local `.mp4` destination via `AVAssetExportSession`.
    public func exportToLocalMP4(
        streamURLString: String,
        destinationURL: URL,
        profile: ProxyProfile? = nil,
        tunnelStatus: TunnelStatus = .disconnected
    ) async throws -> URL {
        guard Self.classifyStreamURL(streamURLString) != .none,
              let sourceURL = URL(string: streamURLString)
        else {
            throw StreamExportError.blockedOrInvalidURL(streamURLString)
        }
        let proxyEnabled = profile?.isEnabled ?? false
        guard ProxyTunnelMonitor.evaluateNavigationPolicy(proxyEnabled: proxyEnabled, tunnelStatus: tunnelStatus).isAllowed else {
            throw StreamExportError.proxyRequiredFailClosed
        }

        let asset = AVURLAsset(url: sourceURL)
        guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough)
            ?? AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality)
        else {
            throw StreamExportError.exportSessionUnavailable
        }

        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try? FileManager.default.removeItem(at: destinationURL)
        }
        exporter.outputURL = destinationURL
        exporter.outputFileType = .mp4
        exporter.shouldOptimizeForNetworkUse = true

        let box = SendableExportBox(exporter)
        activeExport = box
        defer { activeExport = nil }

        if #available(macOS 15.0, *) {
            try await exporter.export(to: destinationURL, as: .mp4)
        } else {
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                box.session.exportAsynchronously {
                    cont.resume()
                }
            }
            if let err = box.session.error {
                throw err
            }
        }
        return destinationURL
    }

    private func orderedStreams() -> [DetectedMediaStream] {
        streamsByID.values.sorted { a, b in
            if a.variants.count != b.variants.count { return a.variants.count > b.variants.count }
            return a.detectedAt > b.detectedAt
        }
    }
}
