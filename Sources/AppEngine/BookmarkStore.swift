// SPDX-License-Identifier: MIT

import CoreC
import Foundation

/// Actor-isolated Firefox-style Bookmark Store backed by `CoreC`'s zero-allocation
/// `core_bookmark_index_t` inverted tag & O(1) keyword index.
public actor BookmarkStore {
    private let handle: CoreArenaHandle
    private var index: OpaquePointer { handle.pointer }
    private var itemsByID: [UInt64: BookmarkItem] = [:]
    private var nextID: UInt64 = 1

    public init() {
        let sz = core_bookmark_index_size() + pw_arena_header_size() + 256
        self.handle = CoreArenaHandle(byteCount: sz, emplace: { core_bookmark_index_create($0) })
    }

    @discardableResult
    public func add(title: String, url: String, folder: String = "Bookmarks Toolbar", keyword: String = "", tags: [String] = []) -> BookmarkItem {
        let id = nextID
        nextID += 1
        let item = BookmarkItem(id: id, title: title, url: url, folder: folder, keyword: keyword, tags: tags)
        itemsByID[id] = item

        var rec = core_bookmark_record_t()
        rec.id = id
        rec.added_unix_s = item.addedUnixS
        Self.copy(title, into: &rec.title, lenOut: &rec.title_len)
        Self.copy(url, into: &rec.url, lenOut: &rec.url_len)
        Self.copy(keyword, into: &rec.keyword, lenOut: &rec.keyword_len)
        Self.copy(folder, into: &rec.folder, lenOut: &rec.folder_len)
        let cappedTags = Array(tags.prefix(Int(CORE_BOOKMARK_MAX_TAGS)))
        rec.tag_count = cappedTags.count
        withUnsafeMutableBytes(of: &rec.tags) { rawTags in
            withUnsafeMutableBytes(of: &rec.tag_lens) { rawLens in
                for (i, t) in cappedTags.enumerated() {
                    let bytes = Array(t.utf8)
                    let n = min(bytes.count, 31)
                    if n > 0, let base = rawTags.baseAddress {
                        bytes.withUnsafeBytes { src in
                            if let sb = src.baseAddress { memcpy(base.advanced(by: i * 32), sb, n) }
                        }
                    }
                    rawLens.storeBytes(of: n, toByteOffset: i * MemoryLayout<Int>.stride, as: Int.self)
                }
            }
        }
        _ = core_bookmark_index_upsert(index, &rec)
        return item
    }

    public func allBookmarks() -> [BookmarkItem] {
        itemsByID.values.sorted { $0.addedUnixS > $1.addedUnixS }
    }

    public func resolveKeyword(_ keyword: String) -> BookmarkItem? {
        let bytes = Array(keyword.utf8)
        var outRec = core_bookmark_record_t()
        let found = bytes.withUnsafeBufferPointer { buf in
            let v = pw_str_view_t(data: buf.baseAddress?.withMemoryRebound(to: CChar.self, capacity: buf.count) { $0 }, len: buf.count)
            return core_bookmark_lookup_keyword(index, v, &outRec)
        }
        return found ? itemsByID[outRec.id] : nil
    }

    public func queryByTag(_ tag: String) -> [BookmarkItem] {
        let bytes = Array(tag.utf8)
        var ids = [UInt64](repeating: 0, count: 256)
        var cnt: Int = 0
        bytes.withUnsafeBufferPointer { buf in
            let v = pw_str_view_t(data: buf.baseAddress?.withMemoryRebound(to: CChar.self, capacity: buf.count) { $0 }, len: buf.count)
            _ = core_bookmark_query_by_tag(index, v, &ids, ids.count, &cnt)
        }
        return ids.prefix(cnt).compactMap { itemsByID[$0] }
    }

    /// Imports bookmarks from Chrome JSON, Safari `Bookmarks.plist`, or Netscape HTML (`bookmarks.html`).
    @discardableResult
    public func importBookmarks(from fileURL: URL) -> Int {
        guard let data = try? Data(contentsOf: fileURL) else { return 0 }
        let ext = fileURL.pathExtension.lowercased()
        if ext == "plist" {
            return importSafariPlist(data)
        }
        if ext == "json" || data.first == UInt8(ascii: "{") {
            return importChromeJSON(data)
        }
        if let html = String(data: data, encoding: .utf8) {
            return importNetscapeHTML(html)
        }
        return 0
    }

    @discardableResult
    public func importChromeJSON(_ data: Data) -> Int {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let roots = root["roots"] as? [String: Any]
        else { return 0 }
        var imported = 0
        func walk(_ node: [String: Any], folder: String) {
            let type = node["type"] as? String ?? ""
            let name = node["name"] as? String ?? folder
            if type == "url", let url = node["url"] as? String, url.lowercased().hasPrefix("http") {
                _ = add(title: name, url: url, folder: folder, tags: ["imported"])
                imported += 1
            } else if let children = node["children"] as? [[String: Any]] {
                for child in children { walk(child, folder: name) }
            }
        }
        for (key, value) in roots {
            if let dict = value as? [String: Any] {
                walk(dict, folder: key == "bookmark_bar" ? "Bookmarks Toolbar" : "Imported")
            }
        }
        return imported
    }

    @discardableResult
    public func importSafariPlist(_ data: Data) -> Int {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return 0
        }
        var imported = 0
        func walk(_ node: [String: Any], folder: String) {
            let folderTitle = (node["Title"] as? String) ?? folder
            if let url = node["URLString"] as? String, url.lowercased().hasPrefix("http") {
                let uriDict = node["URIDictionary"] as? [String: Any]
                let title = (uriDict?["title"] as? String) ?? url
                _ = add(title: title, url: url, folder: folder, tags: ["safari"])
                imported += 1
            }
            if let children = node["Children"] as? [[String: Any]] {
                for child in children { walk(child, folder: folderTitle) }
            }
        }
        walk(plist, folder: "Bookmarks Toolbar")
        return imported
    }

    @discardableResult
    public func importNetscapeHTML(_ html: String) -> Int {
        let pattern = #"<A\s+[^>]*HREF="([^"]+)"[^>]*>([^<]+)</A>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return 0 }
        let ns = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        var imported = 0
        for m in matches where m.numberOfRanges >= 3 {
            let url = ns.substring(with: m.range(at: 1))
            let title = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
            if url.lowercased().hasPrefix("http") {
                _ = add(title: title.isEmpty ? url : title, url: url, folder: "Imported", tags: ["imported"])
                imported += 1
            }
        }
        return imported
    }

    private static func copy<T>(_ s: String, into field: inout T, lenOut: inout Int) {
        let b = Array(s.utf8)
        withUnsafeMutableBytes(of: &field) { dst in
            let n = min(b.count, max(0, dst.count - 1))
            if n > 0, let db = dst.baseAddress {
                b.withUnsafeBytes { src in if let sb = src.baseAddress { memcpy(db, sb, n) } }
            }
            lenOut = n
        }
    }
}
