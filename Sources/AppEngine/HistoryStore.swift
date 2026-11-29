// SPDX-License-Identifier: MIT

import CoreC
import Foundation

/// Strictly on-device, zero-cloud browsing history actor backed by `CoreC`'s arena-emplaced
/// `core_history_engine_t`. Strictly bypasses all `isRelaySession == true` tabs.
public actor HistoryStore {
    private let handle: CoreArenaHandle
    private var engine: OpaquePointer { handle.pointer }
    private var forgetfulDomains: Set<String> = []

    public init() {
        let sz = core_history_engine_size() + pw_arena_header_size() + 256
        self.handle = CoreArenaHandle(
            byteCount: sz,
            emplace: { core_history_engine_create($0) },
            onDeinit: { core_history_purge_all($0) }
        )
    }

    @discardableResult
    public func recordVisit(rawURL: String, title: String, isRelaySession: Bool, visitedAt: Int64 = Int64(Date().timeIntervalSince1970)) -> Bool {
        guard !isRelaySession else { return false }
        var scratch = [UInt8](repeating: 0, count: max(4096, rawURL.utf8.count * 4 + 1024))
        let uBytes = Array(rawURL.utf8)
        let tBytes = Array(title.utf8)
        let eng = engine
        var recorded = false
        scratch.withUnsafeMutableBufferPointer { sb in
            guard let arena = pw_arena_create_in_buffer(sb.baseAddress, sb.count) else { return }
            uBytes.withUnsafeBytes { uRaw in
                let uPtr = uRaw.baseAddress?.assumingMemoryBound(to: CChar.self)
                let uLen = uRaw.count
                tBytes.withUnsafeBytes { tRaw in
                    let tPtr = tRaw.baseAddress?.assumingMemoryBound(to: CChar.self)
                    let uv = pw_str_view_t(data: uPtr, len: uLen)
                    let tv = pw_str_view_t(data: tPtr, len: tRaw.count)
                    _ = core_history_record_visit(eng, arena, uv, tv, visitedAt, false, &recorded)
                }
            }
        }
        return recorded
    }

    public func search(query: String = "", limit: Int = 50, nowUnixS: Int64 = Int64(Date().timeIntervalSince1970)) -> [HistoryVisitItem] {
        let qBytes = Array(query.utf8)
        let cap = max(1, min(limit, Int(CORE_HISTORY_MAX_RECORDS)))
        var hits = [core_history_hit_t](repeating: core_history_hit_t(), count: cap)
        var cnt: Int = 0
        qBytes.withUnsafeBufferPointer { qb in
            let qv = pw_str_view_t(data: qb.baseAddress?.withMemoryRebound(to: CChar.self, capacity: qb.count) { $0 }, len: qb.count)
            _ = core_history_query(engine, qv, nowUnixS, &hits, cap, &cnt)
        }
        return hits.prefix(cnt).map { h in
            HistoryVisitItem(
                id: h.entry.id,
                cleanURL: Self.str(h.entry.clean_url, h.entry.url_len),
                title: Self.str(h.entry.title, h.entry.title_len),
                host: Self.str(h.entry.host, h.entry.host_len),
                visitCount: h.entry.visit_count,
                lastVisitedUnixS: h.entry.last_visited_unix_s,
                frecencyScore: h.frecency_score
            )
        }
    }

    @discardableResult
    public func forgetDomain(_ rawHostOrURL: String) -> Int {
        let bytes = Array(rawHostOrURL.utf8)
        var removed: Int = 0
        bytes.withUnsafeBufferPointer { buf in
            let v = pw_str_view_t(data: buf.baseAddress?.withMemoryRebound(to: CChar.self, capacity: buf.count) { $0 }, len: buf.count)
            _ = core_history_purge_domain(engine, v, &removed)
        }
        return removed
    }

    public func purgeAll() {
        core_history_purge_all(engine)
    }

    public func toggleForgetfulDomain(_ domain: String) -> Bool {
        let reg = Self.extractRegistrableDomain(domain)
        guard !reg.isEmpty else { return false }
        if forgetfulDomains.contains(reg) {
            forgetfulDomains.remove(reg)
            return false
        }
        forgetfulDomains.insert(reg)
        return true
    }

    public func isForgetfulDomain(_ domain: String) -> Bool {
        forgetfulDomains.contains(Self.extractRegistrableDomain(domain))
    }

    public static func extractRegistrableDomain(_ raw: String) -> String {
        let b = Array(raw.utf8)
        var out = [CChar](repeating: 0, count: 128)
        var outLen: Int = 0
        let st = b.withUnsafeBufferPointer { buf in
            let v = pw_str_view_t(data: buf.baseAddress?.withMemoryRebound(to: CChar.self, capacity: buf.count) { $0 }, len: buf.count)
            return core_extract_registrable_domain(v, &out, out.count, &outLen)
        }
        guard st == PW_OK, outLen > 0 else { return "" }
        return out.withUnsafeBytes { String(decoding: $0.prefix(outLen), as: UTF8.self) }
    }

    private static func str<T>(_ field: T, _ len: Int) -> String {
        withUnsafeBytes(of: field) { String(decoding: $0.prefix(min(max(0, len), $0.count)), as: UTF8.self) }
    }
}
