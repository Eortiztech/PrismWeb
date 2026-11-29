// SPDX-License-Identifier: MIT

import CoreC
import Darwin
import Foundation

public struct CnameVerdict: Equatable, Sendable {
    public let requestedHost: String
    public let canonicalHost: String?
    public let isBlocked: Bool
    public let fromCache: Bool
}

/// Actor-isolated DNS CNAME cloaking guard (`AI_CANONNAME`, bounded 2,048-entry LRU)
/// backed by `CoreC`'s zero-allocation binary-searched `core_cname_is_blocked`.
public actor CnameShield {
    private struct Entry {
        let verdict: CnameVerdict
        var tick: UInt64
    }

    private static let dnsQueue = DispatchQueue(label: "com.prismweb.browser.cname-dns", qos: .utility, attributes: .concurrent)

    private let maxEntries: Int
    private let resolver: @Sendable (String) async -> String?
    private var cache: [String: Entry] = [:]
    private var tick: UInt64 = 0

    public init(maxEntries: Int = 2_048, resolver: (@Sendable (String) async -> String?)? = nil) {
        self.maxEntries = max(1, maxEntries)
        self.resolver = resolver ?? Self.resolveSystemCanonicalName
    }

    public func inspectHost(_ host: String) async -> CnameVerdict {
        let norm = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if var hit = cache[norm] {
            tick &+= 1
            hit.tick = tick
            cache[norm] = hit
            return CnameVerdict(requestedHost: norm, canonicalHost: hit.verdict.canonicalHost, isBlocked: hit.verdict.isBlocked, fromCache: true)
        }
        let canon = await resolver(norm)
        let blocked = canon.map { Self.isCanonicalBlocked($0) } ?? false
        let verdict = CnameVerdict(requestedHost: norm, canonicalHost: canon, isBlocked: blocked, fromCache: false)
        tick &+= 1
        cache[norm] = Entry(verdict: verdict, tick: tick)
        if cache.count > maxEntries, let oldest = cache.min(by: { $0.value.tick < $1.value.tick })?.key {
            cache.removeValue(forKey: oldest)
        }
        return verdict
    }

    public func clearCache() {
        cache.removeAll(keepingCapacity: false)
        tick = 0
    }

    public static func isCanonicalBlocked(_ host: String) -> Bool {
        let bytes = Array(host.utf8)
        return bytes.withUnsafeBufferPointer { buf in
            core_cname_is_blocked(buf.baseAddress?.withMemoryRebound(to: CChar.self, capacity: buf.count) { $0 }, buf.count)
        }
    }

    private static func resolveSystemCanonicalName(_ host: String) async -> String? {
        await withCheckedContinuation { cont in
            dnsQueue.async {
                var hints = addrinfo()
                hints.ai_flags = AI_CANONNAME
                hints.ai_family = AF_UNSPEC
                hints.ai_socktype = SOCK_STREAM
                var res: UnsafeMutablePointer<addrinfo>?
                let st = getaddrinfo(host, nil, &hints, &res)
                defer { if let res { freeaddrinfo(res) } }
                guard st == 0, let first = res, let cname = first.pointee.ai_canonname else {
                    cont.resume(returning: nil)
                    return
                }
                cont.resume(returning: String(cString: cname).lowercased())
            }
        }
    }
}
