// SPDX-License-Identifier: MIT

import CoreC
import Foundation

/// Manages Vivaldi-style Start Page Speed Dial tiles and zero-allocation `CoreC` RSS/Atom feed cards.
@MainActor
@Observable
public final class DashboardLayoutStore {
    public var speedDialTiles: [SpeedDialTile]
    public private(set) var feedItems: [FeedCardItem] = []

    public init(
        speedDialTiles: [SpeedDialTile] = [
            SpeedDialTile(title: "Apple Developer", url: "https://developer.apple.com", symbolName: "swift"),
            SpeedDialTile(title: "WebKit", url: "https://webkit.org", symbolName: "safari"),
            SpeedDialTile(title: "Swift.org", url: "https://swift.org", symbolName: "chevron.left.forwardslash.chevron.right"),
            SpeedDialTile(title: "GitHub", url: "https://github.com", symbolName: "network"),
        ]
    ) {
        self.speedDialTiles = speedDialTiles
    }

    public func setPreviewPNG(_ data: Data, for tileID: UUID) {
        guard let idx = speedDialTiles.firstIndex(where: { $0.id == tileID }) else { return }
        speedDialTiles[idx].previewPNGData = data
    }

    public func ingestFeedXML(_ xml: String) {
        let bytes = Array(xml.utf8)
        var rawItems = [core_feed_item_t](repeating: core_feed_item_t(), count: Int(CORE_FEED_MAX_ITEMS))
        var outCount: Int = 0
        bytes.withUnsafeBufferPointer { buf in
            let view = pw_str_view_t(data: buf.baseAddress?.withMemoryRebound(to: CChar.self, capacity: buf.count) { $0 }, len: buf.count)
            _ = core_parse_feed_xml(view, &rawItems, rawItems.count, &outCount)
        }
        self.feedItems = rawItems.prefix(outCount).map { item in
            let title = withUnsafeBytes(of: item.title) { String(decoding: $0.prefix(min(item.title_len, $0.count)), as: UTF8.self) }
            let link = withUnsafeBytes(of: item.link) { String(decoding: $0.prefix(min(item.link_len, $0.count)), as: UTF8.self) }
            return FeedCardItem(title: title, link: link)
        }
    }
}
