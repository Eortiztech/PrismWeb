// SPDX-License-Identifier: MIT

import AppKit
import CoreC
import Foundation

public struct TabID: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: UInt64
    public init(rawValue: UInt64) { self.rawValue = rawValue }
}

public enum BrowserLayoutMode: String, Codable, Sendable {
    case sidebar
    case topBar
}

public enum RelayStatus: String, Codable, Sendable {
    case standby   = "Standby"
    case connected = "Connected"
}

public struct BrowserTabModel: Identifiable, Hashable, Codable, Sendable {
    public let id: TabID
    public var title: String
    public var url: String
    public var isRelaySession: Bool
    public var isPinned: Bool
    public var isForgetful: Bool

    public init(
        id: TabID,
        title: String,
        url: String,
        isRelaySession: Bool = false,
        isPinned: Bool = false,
        isForgetful: Bool = false
    ) {
        self.id = id
        self.title = title
        self.url = url
        self.isRelaySession = isRelaySession
        self.isPinned = isPinned
        self.isForgetful = isForgetful
    }
}

public struct BookmarkItem: Identifiable, Hashable, Codable, Sendable {
    public let id: UInt64
    public var title: String
    public var url: String
    public var folder: String
    public var keyword: String
    public var tags: [String]
    public let addedUnixS: Int64

    public init(
        id: UInt64,
        title: String,
        url: String,
        folder: String = "Bookmarks Toolbar",
        keyword: String = "",
        tags: [String] = [],
        addedUnixS: Int64 = Int64(Date().timeIntervalSince1970)
    ) {
        self.id = id
        self.title = title
        self.url = url
        self.folder = folder
        self.keyword = keyword
        self.tags = tags
        self.addedUnixS = addedUnixS
    }
}

public struct HistoryVisitItem: Identifiable, Hashable, Codable, Sendable {
    public let id: UInt64
    public let cleanURL: String
    public let title: String
    public let host: String
    public let visitCount: UInt32
    public let lastVisitedUnixS: Int64
    public let frecencyScore: Int32

    public init(
        id: UInt64,
        cleanURL: String,
        title: String,
        host: String,
        visitCount: UInt32,
        lastVisitedUnixS: Int64,
        frecencyScore: Int32 = 0
    ) {
        self.id = id
        self.cleanURL = cleanURL
        self.title = title
        self.host = host
        self.visitCount = visitCount
        self.lastVisitedUnixS = lastVisitedUnixS
        self.frecencyScore = frecencyScore
    }
}

public struct SpeedDialTile: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var title: String
    public var url: String
    public var symbolName: String
    public var previewPNGData: Data?

    public init(
        id: UUID = UUID(),
        title: String,
        url: String,
        symbolName: String = "globe",
        previewPNGData: Data? = nil
    ) {
        self.id = id
        self.title = title
        self.url = url
        self.symbolName = symbolName
        self.previewPNGData = previewPNGData
    }
}

public struct FeedCardItem: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public let title: String
    public let link: String

    public init(id: UUID = UUID(), title: String, link: String) {
        self.id = id
        self.title = title
        self.link = link
    }
}

public enum DevToolsTabKind: String, CaseIterable, Sendable {
    case inspector = "Inspector"
    case console   = "Console"
    case network   = "Network"
    case storage   = "Storage"
    case security  = "Security & Shield"
}

public enum DevToolsDockMode: String, CaseIterable, Sendable {
    case bottom   = "Dock Bottom"
    case right    = "Dock Right"
    case detached = "Detached Window"
}

public enum DevToolsColorFormat: String, CaseIterable, Sendable {
    case hex   = "HEX"
    case oklch = "OKLCH"
    case rgb   = "RGB"
    case hsl   = "HSL"
}

public struct DevToolsColorSwatch: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let fgR: Double
    public let fgG: Double
    public let fgB: Double
    public let hex: String
    public let rgbCSS: String
    public let hslCSS: String
    public let oklchCSS: String
    public let contrastRatio: Double
    public let passAANormal: Bool
    public let passAAANormal: Bool
    public let passAALarge: Bool

    public init(
        id: UUID = UUID(),
        fgR: Double, fgG: Double, fgB: Double,
        hex: String, rgbCSS: String, hslCSS: String, oklchCSS: String,
        contrastRatio: Double, passAANormal: Bool, passAAANormal: Bool, passAALarge: Bool
    ) {
        self.id = id
        self.fgR = fgR; self.fgG = fgG; self.fgB = fgB
        self.hex = hex; self.rgbCSS = rgbCSS; self.hslCSS = hslCSS; self.oklchCSS = oklchCSS
        self.contrastRatio = contrastRatio
        self.passAANormal = passAANormal
        self.passAAANormal = passAAANormal
        self.passAALarge = passAALarge
    }

    public var wcagBadge: String {
        let r = String(format: "%.2f:1", contrastRatio)
        if passAAANormal { return "\(r) · AAA Pass" }
        if passAANormal  { return "\(r) · AA Pass" }
        if passAALarge   { return "\(r) · AA Large" }
        return "\(r) · Fail"
    }
}

public struct DevToolsFontFaceModel: Identifiable, Hashable, Sendable {
    public let id: String
    public let family: String
    public let weightLabel: String
    public let style: String
    public let isLoaded: Bool
    public let formatLabel: String

    public init(id: String, family: String, weightLabel: String, style: String, isLoaded: Bool, formatLabel: String) {
        self.id = id
        self.family = family
        self.weightLabel = weightLabel
        self.style = style
        self.isLoaded = isLoaded
        self.formatLabel = formatLabel
    }
}

public enum ResponsivePreset: String, CaseIterable, Sendable {
    case iPhone17Pro = "iPhone 17 Pro"
    case iPadMini    = "iPad mini"
    case laptop      = "Laptop"
    case desktop     = "Desktop"

    public var size: (width: Int, height: Int) {
        switch self {
        case .iPhone17Pro: return (402, 874)
        case .iPadMini:    return (744, 1133)
        case .laptop:      return (1280, 800)
        case .desktop:     return (1920, 1080)
        }
    }
}

public enum AutomationCommand: Hashable, Sendable {
    // Navigation & Page
    case openURL(String)
    case navBack
    case navForward
    case navReload(hard: Bool)
    case exportAIMarkdown
    case copyURL(stripTrackers: Bool)
    case pasteAndGo
    case pageFind
    case pageReaderMode
    case pageSiteDarkMode
    case pageZapElement
    case pageUnhideElements
    // Tabs, Spaces & Layout
    case newTab
    case closeTab
    case selectTab(delta: Int)
    case reopenClosedTab
    case duplicateTab
    case cycleMRUTab
    case stashInactiveTabs
    case switchSpace(Int)
    case toggleSidebar
    case toggleBarOrientation
    case toggleSplitView
    case focusSplitPane(right: Bool)
    case toggleCommandPalette
    case focusAddressBar
    case dismissOverlay
    // Privacy, History & Bookmarks
    case forgetSite(String?)
    case toggleForgetfulDomain
    case purgeHistory
    case openHistoryPanel
    case openDownloadsPanel
    case openFullTextSearch
    case openSettings
    case quickAddBookmark
    case openBookmarkLibrary
    case openBookmarkTag(String)
    case saveAllTabsAsBookmarks
    case toggleBookmarkToolbar
    case importBookmarks
    // Session Relay, Security & Visual
    case toggleRelayPanel
    case newRelayTab
    case disconnectRelay
    case dispatchInput
    case togglePageScripts
    case resetCurrentTab
    case federatedSignIn
    case toggleVisualMode
    case toggleNightLUT
    // Media Engine
    case mediaHandoff
    case mediaPlayPause
    case mediaStepFrame(forward: Bool)
    case mediaPiP
    case mediaAdjustSpeed(delta: Double)
    case mediaSetSpeed(Double)
    case mediaABLoop
    case mediaNextChapter
    case mediaCycleSubtitles
    case mediaCycleAudio
    case mediaShaderPreset(String?)
    case mediaScreenshot
    case mediaToggleMute
    // DevTools
    case toggleDevTools
    case pickElement
    case toggleResponsive
    case pickColor
    case exportHAR
}

// MARK: - Site Safety & Threat Monitor

public enum SiteSafetyLevel: Int, CaseIterable, Codable, Sendable {
    case safe = 0
    case caution = 1
    case critical = 2

    public var label: String {
        switch self {
        case .safe:     return "Safe"
        case .caution:  return "Caution"
        case .critical: return "Action Needed"
        }
    }

    public var symbolName: String {
        switch self {
        case .safe:     return "checkmark.shield"
        case .caution:  return "exclamationmark.shield"
        case .critical: return "xmark.shield"
        }
    }
}

public enum JSThreatKind: Int, Codable, Sendable {
    case none = 0
    case cryptominer = 1
    case obfuscatedLoader = 2
    case skimmerOrExfil = 3
    case malvertisingInjection = 4

    public var displayName: String {
        switch self {
        case .none:                  return "None"
        case .cryptominer:           return "Cryptominer Script"
        case .obfuscatedLoader:      return "Obfuscated Loader"
        case .skimmerOrExfil:        return "Form Skimmer / Exfil"
        case .malvertisingInjection: return "Pop-under Script"
        }
    }
}

public struct SiteSafetySnapshot: Equatable, Sendable {
    public var level: SiteSafetyLevel = .safe
    public var blockedPopups: UInt32 = 0
    public var blockedDownloads: UInt32 = 0
    public var blockedLANProbes: UInt32 = 0
    public var redirectBurstCount: UInt32 = 0
    public var hasOnlySecureContent: Bool = true
    public var isPunycodeOrSuspiciousTLD: Bool = false
    public var tlsWarning: Bool = false
    public var detectedJSThreat: JSThreatKind = .none
    public var scriptsAutoDisabled: Bool = false

    public init() {}
}

// MARK: - Network Proxy Route & Tunnel Monitor

public enum ProxyProviderKind: UInt32, CaseIterable, Codable, Sendable {
    case mullvad = 0
    case proton = 1
    case nordVPN = 2
    case surfshark = 3
    case windscribe = 4

    public var displayName: String {
        var preset = pw_proxy_preset_t()
        if pw_proxy_preset_get(pw_proxy_provider_id_t(rawValue: rawValue), &preset),
           let ptr = preset.display_name {
            return String(cString: ptr)
        }
        return "Custom"
    }

    public var defaultHost: String {
        var preset = pw_proxy_preset_t()
        if pw_proxy_preset_get(pw_proxy_provider_id_t(rawValue: rawValue), &preset),
           let ptr = preset.default_host {
            return String(cString: ptr)
        }
        return "socks5.relays.mullvad.net"
    }

    public var defaultPort: UInt16 {
        var preset = pw_proxy_preset_t()
        if pw_proxy_preset_get(pw_proxy_provider_id_t(rawValue: rawValue), &preset) {
            return preset.default_port
        }
        return 1080
    }

    public var dnsFilterName: String {
        var preset = pw_proxy_preset_t()
        if pw_proxy_preset_get(pw_proxy_provider_id_t(rawValue: rawValue), &preset),
           let ptr = preset.dns_filter_name {
            return String(cString: ptr)
        }
        return "Provider DNS"
    }

    public var exitTimezone: String {
        guard let ptr = pw_timezone_for_proxy_provider(rawValue) else { return "UTC" }
        return String(cString: ptr)
    }

    public var exitTimezoneOffsetMinutes: Int32 {
        pw_timezone_offset_minutes_for_proxy_provider(rawValue)
    }
}

public enum ProxyProtocolKind: UInt32, CaseIterable, Codable, Sendable {
    case socks5 = 0
    case httpsConnect = 1

    public var displayName: String {
        switch self {
        case .socks5:       return "SOCKS5"
        case .httpsConnect: return "HTTPS CONNECT"
        }
    }
}

public struct ProxyProfile: Equatable, Codable, Sendable {
    public var provider: ProxyProviderKind
    public var host: String
    public var port: UInt16
    public var proxyProtocol: ProxyProtocolKind
    public var isEnabled: Bool

    public init(
        provider: ProxyProviderKind = .mullvad,
        host: String? = nil,
        port: UInt16? = nil,
        proxyProtocol: ProxyProtocolKind = .socks5,
        isEnabled: Bool = false
    ) {
        self.provider = provider
        self.host = host ?? provider.defaultHost
        self.port = port ?? provider.defaultPort
        self.proxyProtocol = proxyProtocol
        self.isEnabled = isEnabled
    }
}

public struct ProxyAuthToken: Equatable, Sendable {
    public var username: String
    public var token: String

    public init(username: String, token: String) {
        self.username = username
        self.token = token
    }
}

public enum TunnelStatus: Equatable, Sendable {
    case disconnected
    case verifying
    case active
    case degraded(String)

    public var isActive: Bool {
        if case .active = self { return true }
        return false
    }

    public var label: String {
        switch self {
        case .disconnected:       return "Direct"
        case .verifying:          return "Verifying Route"
        case .active:             return "Route Active"
        case .degraded(let msg):  return "Route Blocked: \(msg)"
        }
    }
}

// MARK: - Dynamic Browser Profile & Search Engines

public enum BrowserProfileMode: UInt32, CaseIterable, Codable, Sendable {
    case safariMacOS = 0
    case chromeMacOS = 1

    public var displayName: String {
        switch self {
        case .safariMacOS: return "Safari (macOS)"
        case .chromeMacOS: return "Chrome (macOS)"
        }
    }
}

public enum SearchEngineKind: UInt32, CaseIterable, Codable, Sendable {
    case duckDuckGo = 0
    case brave = 1
    case startpage = 2
    case kagi = 3

    public var displayName: String {
        switch self {
        case .duckDuckGo: return "DuckDuckGo"
        case .brave:      return "Brave Search"
        case .startpage:  return "Startpage"
        case .kagi:       return "Kagi"
        }
    }
}

// MARK: - Detected Media Streams

public enum DetectedStreamKind: Int, Codable, Sendable {
    case none = 0
    case hlsM3U8 = 1
    case dashMPD = 2
    case directVideo = 3
    case directAudio = 4

    public var badgeLabel: String {
        switch self {
        case .none:        return "None"
        case .hlsM3U8:     return "HLS"
        case .dashMPD:     return "DASH"
        case .directVideo: return "Video"
        case .directAudio: return "Audio"
        }
    }
}

public struct DetectedStreamVariant: Identifiable, Hashable, Sendable {
    public var id: String { streamURLString }
    public let streamURLString: String
    public let bandwidthBps: UInt64
    public let width: UInt32
    public let height: UInt32
    public let frameRate: Double
    public let codecs: String
    public let estimatedDurationSeconds: Double

    public var resolutionLabel: String {
        if width > 0 && height > 0 {
            return "\(height)p"
        }
        return "\(max(1, bandwidthBps / 1000)) kbps"
    }

    public var estimatedSizeMB: Double {
        pw_estimate_stream_size_mb(bandwidthBps, estimatedDurationSeconds)
    }

    public init(
        streamURLString: String,
        bandwidthBps: UInt64,
        width: UInt32,
        height: UInt32,
        frameRate: Double,
        codecs: String,
        estimatedDurationSeconds: Double
    ) {
        self.streamURLString = streamURLString
        self.bandwidthBps = bandwidthBps
        self.width = width
        self.height = height
        self.frameRate = frameRate
        self.codecs = codecs
        self.estimatedDurationSeconds = estimatedDurationSeconds
    }
}

public struct DetectedMediaStream: Identifiable, Hashable, Sendable {
    public var id: String { urlString }
    public let urlString: String
    public let host: String?
    public let title: String
    public let kind: DetectedStreamKind
    public let mimeType: String
    public let contentLengthBytes: Int64?
    public let durationSeconds: Double?
    public let variants: [DetectedStreamVariant]
    public let detectedAt: Date

    public init(
        urlString: String,
        host: String?,
        title: String,
        kind: DetectedStreamKind,
        mimeType: String,
        contentLengthBytes: Int64?,
        durationSeconds: Double?,
        variants: [DetectedStreamVariant],
        detectedAt: Date
    ) {
        self.urlString = urlString
        self.host = host
        self.title = title
        self.kind = kind
        self.mimeType = mimeType
        self.contentLengthBytes = contentLengthBytes
        self.durationSeconds = durationSeconds
        self.variants = variants
        self.detectedAt = detectedAt
    }
}

/// RAII Sendable wrapper for a fixed-size C17 arena backing buffer + emplaced opaque handle.
/// Zeroizes via `core_secure_zero` and deallocates deterministically on deinit.
internal final class CoreArenaHandle: @unchecked Sendable {
    let backing: UnsafeMutableRawBufferPointer
    let pointer: OpaquePointer
    private let onDeinit: (@Sendable (OpaquePointer) -> Void)?

    init(
        byteCount: Int,
        alignment: Int = 16,
        emplace: (OpaquePointer) -> OpaquePointer?,
        onDeinit: (@Sendable (OpaquePointer) -> Void)? = nil
    ) {
        let mem = UnsafeMutableRawBufferPointer.allocate(byteCount: byteCount, alignment: alignment)
        mem.initializeMemory(as: UInt8.self, repeating: 0)
        guard let arena = pw_arena_create_in_buffer(mem.baseAddress?.assumingMemoryBound(to: UInt8.self), byteCount),
              let ptr = emplace(arena) else {
            mem.deallocate()
            fatalError("Failed to emplace CoreC arena object")
        }
        self.backing = mem
        self.pointer = ptr
        self.onDeinit = onDeinit
    }

    deinit {
        onDeinit?(pointer)
        if let base = backing.baseAddress {
            core_secure_zero(base, backing.count)
        }
        backing.deallocate()
    }
}
