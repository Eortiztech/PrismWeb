// SPDX-License-Identifier: MIT

import AppKit
import Foundation
import Network

/// Unified `search-cmd://` deep-link router (covering all 3 Stream Deck pages + extended library),
/// `PrismWeb.sdef` AppleScript bridge, and loopback-only `http://127.0.0.1:9420/status` JSON telemetry server.
public enum AutomationRouter {
    public static func parseDeepLink(_ url: URL) -> AutomationCommand? {
        guard url.scheme?.lowercased() == "search-cmd" else { return nil }
        let host = url.host?.lowercased() ?? ""
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        let action = path.isEmpty ? host : "\(host)/\(path)"
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let params = Dictionary(uniqueKeysWithValues: (comps?.queryItems ?? []).map { ($0.name.lowercased(), $0.value ?? "") })

        switch action {
        // Navigation & Page
        case "open":
            guard let target = params["url"], !target.isEmpty else { return nil }
            return .openURL(target)
        case "nav/back":                    return .navBack
        case "nav/forward":                 return .navForward
        case "nav/reload":                  return .navReload(hard: false)
        case "nav/hard-reload":             return .navReload(hard: true)
        case "page/export-ai-md":           return .exportAIMarkdown
        case "page/find":                   return .pageFind
        case "page/reader":                 return .pageReaderMode
        case "page/dark-mode":              return .pageSiteDarkMode
        case "page/zap":                    return .pageZapElement
        case "page/unhide":                 return .pageUnhideElements
        case "url/clean-copy":              return .copyURL(stripTrackers: true)
        case "url/copy":                    return .copyURL(stripTrackers: false)
        case "url/paste-go":                return .pasteAndGo

        // Tabs, Spaces & Layout
        case "tab/new":                     return .newTab
        case "tab/close":                   return .closeTab
        case "tab/prev":                    return .selectTab(delta: -1)
        case "tab/next":                    return .selectTab(delta: 1)
        case "tab/reopen":                  return .reopenClosedTab
        case "tab/duplicate":               return .duplicateTab
        case "tab/mru":                     return .cycleMRUTab
        case "tab/stash-inactive":          return .stashInactiveTabs
        case "space/1":                     return .switchSpace(1)
        case "space/2":                     return .switchSpace(2)
        case "space/3":                     return .switchSpace(3)
        case "ui/toggle-sidebar":           return .toggleSidebar
        case "ui/toggle-bar-orientation":   return .toggleBarOrientation
        case "ui/command-palette":          return .toggleCommandPalette
        case "ui/focus-address":            return .focusAddressBar
        case "ui/dismiss":                  return .dismissOverlay
        case "ui/toggle-visual-mode":       return .toggleVisualMode
        case "ui/history":                  return .openHistoryPanel
        case "ui/downloads":                return .openDownloadsPanel
        case "ui/fulltext-search":          return .openFullTextSearch
        case "ui/settings":                 return .openSettings
        case "layout/split":                return .toggleSplitView
        case "layout/focus-left":           return .focusSplitPane(right: false)
        case "layout/focus-right":          return .focusSplitPane(right: true)
        case "display/toggle-lut":          return .toggleNightLUT

        // Privacy, History & Bookmarks
        case "history/forget-domain", "forget-site":
            return .forgetSite(params["domain"] ?? params["url"])
        case "history/purge":               return .purgeHistory
        case "shield/toggle-forgetful":     return .toggleForgetfulDomain
        case "bookmark/quick-add":          return .quickAddBookmark
        case "bookmark/library":            return .openBookmarkLibrary
        case "bookmark/open-tag":           return .openBookmarkTag(params["tag"] ?? "workspace")
        case "bookmark/save-all-tabs":      return .saveAllTabsAsBookmarks
        case "bookmark/toggle-toolbar":     return .toggleBookmarkToolbar
        case "bookmark/import":             return .importBookmarks

        // Session Relay & Security
        case "relay/toggle":                return .toggleRelayPanel
        case "relay/new-session":           return .newRelayTab
        case "relay/disconnect":            return .disconnectRelay
        case "security/dispatch-input":     return .dispatchInput
        case "security/toggle-js":          return .togglePageScripts
        case "security/reset-tab":          return .resetCurrentTab
        case "session/federated-signin":    return .federatedSignIn

        // Media Engine
        case "media/handoff":               return .mediaHandoff
        case "media/play-pause":            return .mediaPlayPause
        case "media/step-back":             return .mediaStepFrame(forward: false)
        case "media/step-forward":          return .mediaStepFrame(forward: true)
        case "media/pip":                   return .mediaPiP
        case "media/speed-down":            return .mediaAdjustSpeed(delta: -0.25)
        case "media/speed-up":              return .mediaAdjustSpeed(delta: 0.25)
        case "media/speed":
            let rate = params["rate"].flatMap(Double.init) ?? 1.0
            return .mediaSetSpeed(rate)
        case "media/ab-loop":               return .mediaABLoop
        case "media/next-chapter":          return .mediaNextChapter
        case "media/cycle-subtitles":       return .mediaCycleSubtitles
        case "media/cycle-audio":           return .mediaCycleAudio
        case "media/shader":                return .mediaShaderPreset(params["preset"])
        case "media/screenshot":            return .mediaScreenshot
        case "media/toggle-mute":           return .mediaToggleMute

        // DevTools
        case "devtools/toggle":             return .toggleDevTools
        case "devtools/pick-element":       return .pickElement
        case "devtools/responsive":         return .toggleResponsive
        case "devtools/eyedropper":         return .pickColor
        case "devtools/export-har":         return .exportHAR
        default:
            return nil
        }
    }
}

/// Loopback-only (`127.0.0.1:9420`) HTTP JSON status telemetry server (`GET /status`).
public actor LocalTelemetryStatusServer {
    private var listener: NWListener?
    private let port: UInt16

    public init(port: UInt16 = 9420) {
        self.port = port
    }

    public func start(statusProvider: @escaping @Sendable () async -> String) throws {
        guard listener == nil else { return }
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port) ?? 9420)
        let l = try NWListener(using: params)
        l.newConnectionHandler = { conn in
            conn.start(queue: .global(qos: .utility))
            conn.receive(minimumIncompleteLength: 1, maximumLength: 2048) { _, _, _, _ in
                Task {
                    let body = await statusProvider()
                    let resp = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
                    conn.send(content: Data(resp.utf8), completion: .contentProcessed { _ in conn.cancel() })
                }
            }
        }
        l.start(queue: .global(qos: .utility))
        self.listener = l
    }

    public func stop() {
        listener?.cancel()
        listener = nil
    }
}

@MainActor
public final class AutomationRegistry {
    public static let shared = AutomationRegistry()
    public weak var coordinator: WebCoordinator?
}

@objc(OpenSanitizedURLCommand)
public final class OpenSanitizedURLCommand: NSScriptCommand {
    public override func performDefaultImplementation() -> Any? {
        guard let raw = directParameter as? String, !raw.isEmpty else { return nil }
        Task { @MainActor in await AutomationRegistry.shared.coordinator?.execute(.openURL(raw)) }
        return nil
    }
}

@objc(ForgetSiteCommand)
public final class ForgetSiteCommand: NSScriptCommand {
    public override func performDefaultImplementation() -> Any? {
        let target = directParameter as? String
        Task { @MainActor in await AutomationRegistry.shared.coordinator?.execute(.forgetSite(target)) }
        return "{\"ok\":true}"
    }
}

@objc(ToggleDevToolsCommand)
public final class ToggleDevToolsCommand: NSScriptCommand {
    public override func performDefaultImplementation() -> Any? {
        Task { @MainActor in await AutomationRegistry.shared.coordinator?.execute(.toggleDevTools) }
        return nil
    }
}

@objc(PickColorCommand)
public final class PickColorCommand: NSScriptCommand {
    public override func performDefaultImplementation() -> Any? {
        Task { @MainActor in await AutomationRegistry.shared.coordinator?.execute(.pickColor) }
        return nil
    }
}

@objc(MediaHandoffCommand)
public final class MediaHandoffCommand: NSScriptCommand {
    public override func performDefaultImplementation() -> Any? {
        Task { @MainActor in await AutomationRegistry.shared.coordinator?.execute(.mediaHandoff) }
        return nil
    }
}

@objc(ExportMarkdownCommand)
public final class ExportMarkdownCommand: NSScriptCommand {
    public override func performDefaultImplementation() -> Any? {
        Task { @MainActor in await AutomationRegistry.shared.coordinator?.execute(.exportAIMarkdown) }
        return nil
    }
}

@objc(ToggleScriptsCommand)
public final class ToggleScriptsCommand: NSScriptCommand {
    public override func performDefaultImplementation() -> Any? {
        Task { @MainActor in await AutomationRegistry.shared.coordinator?.execute(.togglePageScripts) }
        return nil
    }
}

@objc(ResetTabCommand)
public final class ResetTabCommand: NSScriptCommand {
    public override func performDefaultImplementation() -> Any? {
        Task { @MainActor in await AutomationRegistry.shared.coordinator?.execute(.resetCurrentTab) }
        return nil
    }
}
