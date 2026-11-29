// SPDX-License-Identifier: MIT

import CoreC
import Foundation
import Network
import Security

/// Deterministic result of probing a proxy endpoint.
public struct ProxyProbeResult: Equatable, Sendable {
    public let reachable: Bool
    public let failureReason: String?

    public static let success = ProxyProbeResult(reachable: true, failureReason: nil)
    public static func failure(_ reason: String) -> ProxyProbeResult {
        ProxyProbeResult(reachable: false, failureReason: reason)
    }
}

/// Fail-closed navigation policy evaluation for proxied sessions.
public enum ProxyNavigationPolicy: Equatable, Sendable {
    case allow
    case blockFailClosed(String)

    public var isAllowed: Bool {
        if case .allow = self { return true }
        return false
    }
}

/// Injectable network probe seam for deterministic offline unit testing.
public protocol ProxyEndpointProber: Sendable {
    func probe(profile: ProxyProfile) async -> ProxyProbeResult
}

/// Production `Network.framework` (`NWConnection`) TCP & RFC 1928 SOCKS5 reachability verifier.
public struct NetworkProxyProber: ProxyEndpointProber {
    private let timeoutSeconds: TimeInterval

    public init(timeoutSeconds: TimeInterval = 5.0) {
        self.timeoutSeconds = timeoutSeconds
    }

    public func probe(profile: ProxyProfile) async -> ProxyProbeResult {
        guard ProxyTunnelMonitor.validateEndpoint(host: profile.host, port: profile.port),
              let nwPort = NWEndpoint.Port(rawValue: profile.port)
        else {
            return .failure("Invalid endpoint \(profile.host):\(profile.port)")
        }

        let queue = DispatchQueue(label: "com.prismweb.proxy.probe.\(UUID().uuidString)")
        let connection = NWConnection(host: NWEndpoint.Host(profile.host), port: nwPort, using: .tcp)

        return await withCheckedContinuation { continuation in
            let box = ProxyProbeBox(continuation: continuation, connection: connection)
            let timeout = timeoutSeconds
            let host = profile.host
            let port = profile.port

            let timer = Task {
                try? await Task.sleep(for: .seconds(timeout))
                guard !Task.isCancelled else { return }
                box.finish(.failure("Handshake timed out (\(host):\(port))"))
            }
            box.attachTimeout(timer)

            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if profile.proxyProtocol == .socks5 {
                        Self.performSocks5Greeting(connection: connection, host: host, box: box)
                    } else {
                        box.finish(.success)
                    }
                case .failed(let err):
                    box.finish(.failure("Unreachable: \(err.localizedDescription)"))
                case .waiting(let err):
                    box.finish(.failure("Network unavailable: \(err.localizedDescription)"))
                case .cancelled:
                    box.finish(.failure("Probe cancelled"))
                default:
                    break
                }
            }
            connection.start(queue: queue)
        }
    }

    private static func performSocks5Greeting(connection: NWConnection, host: String, box: ProxyProbeBox) {
        let greeting = Data([0x05, 0x02, 0x00, 0x02])
        connection.send(content: greeting, completion: .contentProcessed { sendErr in
            if let sendErr {
                box.finish(.failure("SOCKS5 greeting failed: \(sendErr.localizedDescription)"))
                return
            }
            connection.receive(minimumIncompleteLength: 2, maximumLength: 2) { data, _, _, recvErr in
                if let recvErr {
                    box.finish(.failure("SOCKS5 reply error: \(recvErr.localizedDescription)"))
                    return
                }
                guard let data, data.count == 2 else {
                    box.finish(.failure("Truncated SOCKS5 reply from \(host)"))
                    return
                }
                let ver = data[data.startIndex]
                let method = data[data.index(after: data.startIndex)]
                guard ver == 0x05, method != 0xFF else {
                    box.finish(.failure("SOCKS5 handshake rejected by \(host)"))
                    return
                }
                box.finish(.success)
            }
        })
    }
}

private final class ProxyProbeBox: @unchecked Sendable {
    private let lock = NSLock()
    private var resolved = false
    private var timeoutTask: Task<Void, Never>?
    private let continuation: CheckedContinuation<ProxyProbeResult, Never>
    private let connection: NWConnection

    init(continuation: CheckedContinuation<ProxyProbeResult, Never>, connection: NWConnection) {
        self.continuation = continuation
        self.connection = connection
    }

    func attachTimeout(_ task: Task<Void, Never>) {
        lock.lock()
        if resolved {
            lock.unlock()
            task.cancel()
            return
        }
        timeoutTask = task
        lock.unlock()
    }

    func finish(_ result: ProxyProbeResult) {
        lock.lock()
        guard !resolved else {
            lock.unlock()
            return
        }
        resolved = true
        let t = timeoutTask
        timeoutTask = nil
        lock.unlock()

        t?.cancel()
        connection.stateUpdateHandler = nil
        connection.cancel()
        continuation.resume(returning: result)
    }
}

/// Persists proxy profile metadata (`UserDefaults`) and auth tokens in the macOS Keychain
/// (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`), scrubbing transient bytes via `core_secure_zero`.
public actor ProxyConfigStore {
    private static let profileKey = "com.prismweb.proxy.profile.v1"
    private static let keychainService = "com.prismweb.proxy.token"
    private static let keychainAccount = "default"

    private let defaultsSuiteName: String?

    public init(defaultsSuiteName: String? = nil) {
        self.defaultsSuiteName = defaultsSuiteName
    }

    private func defaults() -> UserDefaults {
        if let suite = defaultsSuiteName, let ud = UserDefaults(suiteName: suite) {
            return ud
        }
        return .standard
    }

    public func loadProfile() -> ProxyProfile? {
        guard let data = defaults().data(forKey: Self.profileKey) else { return nil }
        return try? JSONDecoder().decode(ProxyProfile.self, from: data)
    }

    public func save(profile: ProxyProfile, auth: ProxyAuthToken?) throws {
        guard ProxyTunnelMonitor.validateEndpoint(host: profile.host, port: profile.port) else {
            throw NSError(domain: "PrismWeb.Proxy", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid proxy endpoint"])
        }
        let encoded = try JSONEncoder().encode(profile)
        defaults().set(encoded, forKey: Self.profileKey)
        if let auth {
            try storeKeychainToken(auth)
        }
    }

    public func loadAuthToken() -> ProxyAuthToken? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: Self.keychainService,
            kSecAttrAccount: Self.keychainAccount,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        var bytes = [UInt8](data)
        defer {
            bytes.withUnsafeMutableBytes { raw in
                if let base = raw.baseAddress { core_secure_zero(base, raw.count) }
            }
        }
        guard let sep = bytes.firstIndex(of: 0x0A) else { return nil }
        let user = String(decoding: bytes[..<sep], as: UTF8.self)
        let tok = String(decoding: bytes[bytes.index(after: sep)...], as: UTF8.self)
        return ProxyAuthToken(username: user, token: tok)
    }

    public func deleteSavedProxy() {
        defaults().removeObject(forKey: Self.profileKey)
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: Self.keychainService,
            kSecAttrAccount: Self.keychainAccount
        ]
        SecItemDelete(query as CFDictionary)
    }

    private func storeKeychainToken(_ auth: ProxyAuthToken) throws {
        var payload = Array(auth.username.utf8)
        payload.append(0x0A)
        payload.append(contentsOf: auth.token.utf8)
        defer {
            payload.withUnsafeMutableBytes { raw in
                if let base = raw.baseAddress { core_secure_zero(base, raw.count) }
            }
        }
        let data = Data(payload)
        let deleteQuery: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: Self.keychainService,
            kSecAttrAccount: Self.keychainAccount
        ]
        SecItemDelete(deleteQuery as CFDictionary)

        let addQuery: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: Self.keychainService,
            kSecAttrAccount: Self.keychainAccount,
            kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecValueData: data
        ]
        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }
}

/// Actor-isolated proxy tunnel reachability monitor & macOS 14+ `ProxyConfiguration` builder.
public actor ProxyTunnelMonitor {
    public private(set) var status: TunnelStatus = .disconnected
    public private(set) var monitoredProfile: ProxyProfile?

    private let prober: any ProxyEndpointProber
    private let pollIntervalSeconds: UInt64
    private var periodicTask: Task<Void, Never>?

    public init(
        prober: any ProxyEndpointProber = NetworkProxyProber(),
        pollIntervalSeconds: UInt64 = 30
    ) {
        self.prober = prober
        self.pollIntervalSeconds = max(1, pollIntervalSeconds)
    }

    deinit {
        periodicTask?.cancel()
    }

    public nonisolated static func validateEndpoint(host: String, port: UInt16) -> Bool {
        host.withCString { pw_validate_endpoint($0, port) }
    }

    public nonisolated static func evaluateNavigationPolicy(
        proxyEnabled: Bool,
        tunnelStatus: TunnelStatus
    ) -> ProxyNavigationPolicy {
        guard proxyEnabled else { return .allow }
        switch tunnelStatus {
        case .active:
            return .allow
        case .disconnected:
            return .blockFailClosed("Configured network route is disconnected")
        case .verifying:
            return .blockFailClosed("Verifying configured network route")
        case .degraded(let reason):
            return .blockFailClosed(reason)
        }
    }

    public nonisolated static func makeProxyConfiguration(
        profile: ProxyProfile,
        auth: ProxyAuthToken?
    ) -> ProxyConfiguration? {
        guard profile.isEnabled,
              validateEndpoint(host: profile.host, port: profile.port),
              let port = NWEndpoint.Port(rawValue: profile.port)
        else { return nil }

        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(profile.host), port: port)
        var config: ProxyConfiguration
        switch profile.proxyProtocol {
        case .socks5:
            config = ProxyConfiguration(socksv5Proxy: endpoint)
        case .httpsConnect:
            config = ProxyConfiguration(httpCONNECTProxy: endpoint, tlsOptions: NWProtocolTLS.Options())
        }
        if let auth, !auth.username.isEmpty {
            config.applyCredential(username: auth.username, password: auth.token)
        }
        return config
    }

    @discardableResult
    public func startMonitoring(profile: ProxyProfile) async -> TunnelStatus {
        periodicTask?.cancel()
        periodicTask = nil
        monitoredProfile = profile

        guard profile.isEnabled else {
            status = .disconnected
            return status
        }

        status = .verifying
        let first = await probeOnce(profile: profile)
        let interval = pollIntervalSeconds
        periodicTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled, let self else { break }
                _ = await self.probeOnce(profile: profile)
            }
        }
        return first
    }

    public func stopMonitoring() {
        periodicTask?.cancel()
        periodicTask = nil
        monitoredProfile = nil
        status = .disconnected
    }

    @discardableResult
    public func probeOnce(profile: ProxyProfile) async -> TunnelStatus {
        let result = await prober.probe(profile: profile)
        status = result.reachable ? .active : .degraded(result.failureReason ?? "Endpoint unreachable")
        return status
    }
}
