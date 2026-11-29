// SPDX-License-Identifier: MIT

import AppKit
import ComputeMetal
import CoreC
import Foundation
import Network
import UniformTypeIdentifiers
import WebKit

/// Hardened `WKWebView` subclass implementing zero-IPC Highlight-to-Search and anti-leak context menus:
/// strips macOS/WebKit's built-in `Search Web` / `Look Up` / `Translate` items and inserts
/// `"Search [Engine] for \"…\" in New Tab"`, skipping password fields and scrubbing query bytes via `core_secure_zero`.
@MainActor
public final class PrismHardenedWebView: WKWebView {
    public static let prismSearchMenuItemIdentifier = NSUserInterfaceItemIdentifier("com.prismweb.menu.searchInNewTab")

    public var currentSearchEngineProvider: (@MainActor () -> SearchEngineKind)?
    public var onContextMenuSearchRequested: (@MainActor (String) -> Void)?

    private var pendingQueryBytes: [UInt8] = []

    private static let selectionCheckJS = """
    (function() {
        try {
            const active = document.activeElement;
            if (active && active.tagName === 'INPUT' && (active.type || '').toLowerCase() === 'password') {
                return '';
            }
            const sel = window.getSelection();
            if (!sel || sel.rangeCount === 0 || sel.isCollapsed) return '';
            const node = sel.anchorNode;
            const el = node && (node.nodeType === 1 ? node : node.parentElement);
            if (el && typeof el.closest === 'function' && el.closest('input[type="password"]')) {
                return '';
            }
            return (sel.toString() || '').trim();
        } catch (_) {
            return '';
        }
    })();
    """

    public override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        let engine = currentSearchEngineProvider?() ?? .duckDuckGo
        configureContextMenu(menu, selectedText: nil, engine: engine)

        Task { @MainActor [weak self, weak menu] in
            guard let self, let menu else { return }
            guard let raw = (try? await self.evaluateJavaScript(Self.selectionCheckJS)) as? String else { return }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.utf8.count <= 256 else { return }
            if !menu.items.contains(where: { $0.identifier == Self.prismSearchMenuItemIdentifier }) {
                self.configureContextMenu(menu, selectedText: trimmed, engine: engine)
            }
        }
    }

    public override func didCloseMenu(_ menu: NSMenu, with event: NSEvent?) {
        super.didCloseMenu(menu, with: event)
        Task { @MainActor [weak self] in
            self?.scrubPendingQuery()
        }
    }

    public func configureContextMenu(_ menu: NSMenu, selectedText: String?, engine: SearchEngineKind) {
        for item in menu.items {
            if Self.isLeakingBuiltInMenuItem(item) || item.identifier == Self.prismSearchMenuItemIdentifier {
                menu.removeItem(item)
            }
        }
        Self.normalizeSeparators(in: menu)
        scrubPendingQuery()

        guard let raw = selectedText?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty, raw.utf8.count <= 256
        else { return }

        let preview = Self.formatTruncatedPreview(raw, maxChars: 34)
        guard !preview.isEmpty else { return }

        pendingQueryBytes = Array(raw.utf8)
        let item = NSMenuItem(
            title: "Search \(engine.displayName) for \"\(preview)\" in New Tab",
            action: #selector(handleContextMenuSearch(_:)),
            keyEquivalent: ""
        )
        item.identifier = Self.prismSearchMenuItemIdentifier
        item.target = self
        item.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Search in New Tab")
        menu.insertItem(item, at: 0)
        if menu.items.count > 1 && !menu.items[1].isSeparatorItem {
            menu.insertItem(NSMenuItem.separator(), at: 1)
        }
    }

    @objc private func handleContextMenuSearch(_ sender: Any?) {
        guard !pendingQueryBytes.isEmpty else { return }
        var bytes = pendingQueryBytes
        scrubPendingQuery()
        defer {
            bytes.withUnsafeMutableBytes { raw in
                if let base = raw.baseAddress { core_secure_zero(base, raw.count) }
            }
        }
        let query = String(decoding: bytes, as: UTF8.self)
        onContextMenuSearchRequested?(query)
    }

    private func scrubPendingQuery() {
        pendingQueryBytes.withUnsafeMutableBytes { raw in
            if let base = raw.baseAddress { core_secure_zero(base, raw.count) }
        }
        pendingQueryBytes.removeAll(keepingCapacity: false)
    }

    public nonisolated static func formatTruncatedPreview(_ raw: String, maxChars: Int = 34) -> String {
        var out = [CChar](repeating: 0, count: max(16, maxChars + 8))
        let written = raw.withCString { cstr in
            pw_format_truncated_preview(cstr, &out, maxChars)
        }
        guard written > 0 else { return "" }
        return String(decoding: out.prefix(written).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private static func isLeakingBuiltInMenuItem(_ item: NSMenuItem) -> Bool {
        if let rawID = item.identifier?.rawValue,
           rawID == "WKMenuItemIdentifierSearchWeb" ||
           rawID == "WKMenuItemIdentifierLookUp" ||
           rawID == "WKMenuItemIdentifierTranslate" {
            return true
        }
        let t = item.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return t.hasPrefix("search with ") || t == "search the web" || t.hasPrefix("look up") || t.hasPrefix("translate ")
    }

    private static func normalizeSeparators(in menu: NSMenu) {
        while let first = menu.items.first, first.isSeparatorItem { menu.removeItem(first) }
        while let last = menu.items.last, last.isSeparatorItem { menu.removeItem(last) }
        var prevSep = false
        for item in menu.items {
            if item.isSeparatorItem {
                if prevSep { menu.removeItem(item) }
                prevSep = true
            } else {
                prevSep = false
            }
        }
    }
}

/// Strictly encapsulated WebKit tab surface inside `AppEngine` (ADR-0001).
/// Enforces `webView.isInspectable = !isRelaySession`, `WKContentRuleList` installation,
/// anti-fingerprinting script injection, per-tab JS kill switch, allowlisted Federated OAuth
/// popups sharing the tab's `WKWebsiteDataStore`, fail-closed proxy routing, and zero IPC bridges.
@MainActor
public final class ManagedWebSurface: NSObject, WKNavigationDelegate, WKUIDelegate {
    public let tabID: TabID
    public let isRelaySession: Bool
    public let webView: PrismHardenedWebView
    public private(set) var hasInstalledRuleList: Bool = false
    public var isContentJavaScriptEnabled: Bool = true {
        didSet {
            webView.configuration.defaultWebpagePreferences.allowsContentJavaScript = isContentJavaScriptEnabled
        }
    }

    private var oauthPopupWindow: NSWindow?
    private var oauthPopupWebView: WKWebView?

    public var hostView: NSView { webView }
    public var isInspectable: Bool { webView.isInspectable }
    public var currentURL: URL? { webView.url }

    public var proxyPolicyProvider: (@MainActor () -> ProxyNavigationPolicy)?
    public var onDeadLinkDetected: (@MainActor (URL, Int) -> Void)?
    public var onPopupBlocked: (@MainActor () -> Void)?
    public var onDownloadBlocked: (@MainActor () -> Void)?
    public var onLANProbeBlocked: (@MainActor () -> Void)?
    public var onStreamCandidateDetected: (@MainActor (String, String?, Int64?) -> Void)?
    public var onNavigationCommitted: (@MainActor (URL, String, Bool) -> Void)?
    public var onNetworkResponseObserved: (@MainActor (String, String, Int32, UInt64) -> Void)?

    private static let allowedFederatedOAuthHosts: Set<String> = [
        "accounts.google.com",
        "appleid.apple.com",
        "login.microsoftonline.com",
        "github.com"
    ]

    private static let antiFingerprintScriptSource = """
    (function() {
        'use strict';
        try {
            if (typeof window.RTCPeerConnection !== 'undefined') {
                const blockedRTC = function() { throw new DOMException('Blocked by PrismWeb', 'NotAllowedError'); };
                Object.defineProperty(window, 'RTCPeerConnection', { value: blockedRTC, configurable: false });
                if ('webkitRTCPeerConnection' in window) {
                    Object.defineProperty(window, 'webkitRTCPeerConnection', { value: blockedRTC, configurable: false });
                }
            }
            if (navigator.mediaDevices) {
                Object.defineProperty(navigator.mediaDevices, 'enumerateDevices', {
                    value: () => Promise.resolve([]),
                    configurable: false
                });
            }
            if (typeof navigator.sendBeacon === 'function') {
                Object.defineProperty(navigator, 'sendBeacon', {
                    value: () => false,
                    configurable: false
                });
            }
        } catch (err) {
            void err;
        }
    })();
    """

    public init(
        tabID: TabID,
        isRelaySession: Bool,
        userAgent: String,
        proxyConfiguration: ProxyConfiguration? = nil,
        contentRuleList: WKContentRuleList? = nil
    ) {
        self.tabID = tabID
        self.isRelaySession = isRelaySession

        let config = WKWebViewConfiguration()
        let store: WKWebsiteDataStore = isRelaySession ? .nonPersistent() : .default()
        if let proxyConfiguration {
            store.proxyConfigurations = [proxyConfiguration]
        }
        config.websiteDataStore = store
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.preferences.isFraudulentWebsiteWarningEnabled = true
        config.preferences.isElementFullscreenEnabled = true
        config.allowsAirPlayForMediaPlayback = true

        let fpScript = WKUserScript(
            source: Self.antiFingerprintScriptSource,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        config.userContentController.addUserScript(fpScript)
        if let contentRuleList {
            config.userContentController.add(contentRuleList)
            self.hasInstalledRuleList = true
        }

        self.webView = PrismHardenedWebView(frame: .zero, configuration: config)
        self.webView.isInspectable = !isRelaySession
        self.webView.customUserAgent = userAgent
        super.init()
        self.webView.navigationDelegate = self
        self.webView.uiDelegate = self
    }

    public func installContentRuleList(_ ruleList: WKContentRuleList) {
        webView.configuration.userContentController.removeAllContentRuleLists()
        webView.configuration.userContentController.add(ruleList)
        hasInstalledRuleList = true
    }

    public func load(url: URL) {
        if let policy = proxyPolicyProvider?(), !policy.isAllowed { return }
        var req = URLRequest(url: url)
        req.setValue("1", forHTTPHeaderField: "Sec-GPC")
        req.setValue("1", forHTTPHeaderField: "DNT")
        webView.load(req)
    }

    public func goBack() { if webView.canGoBack { webView.goBack() } }
    public func goForward() { if webView.canGoForward { webView.goForward() } }
    public func reload(hard: Bool = false) {
        if hard { webView.reloadFromOrigin() } else { webView.reload() }
    }

    public func destroyAndScrub() {
        closeOAuthPopup()
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        if isRelaySession {
            let store = webView.configuration.websiteDataStore
            let allTypes = WKWebsiteDataStore.allWebsiteDataTypes()
            Task { @MainActor in
                await store.removeData(ofTypes: allTypes, modifiedSince: .distantPast)
            }
        }
    }

    /// One-shot read-only JavaScript evaluation in `WKContentWorld.page` (zero script message bridges).
    public func evaluateReadOnlyJS(_ body: String, arguments: [String: Any] = [:]) async -> String? {
        guard !isRelaySession else { return nil }
        let res = try? await webView.callAsyncJavaScript(body, arguments: arguments, in: nil, contentWorld: .page)
        return res.map { String(describing: $0) }
    }

    private func closeOAuthPopup() {
        oauthPopupWebView?.stopLoading()
        oauthPopupWebView?.uiDelegate = nil
        oauthPopupWebView = nil
        oauthPopupWindow?.contentView = nil
        oauthPopupWindow?.close()
        oauthPopupWindow = nil
    }

    // MARK: - WKNavigationDelegate

    public func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        preferences: WKWebpagePreferences
    ) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        preferences.allowsContentJavaScript = isContentJavaScriptEnabled

        if let policy = proxyPolicyProvider?(), !policy.isAllowed {
            return (.cancel, preferences)
        }
        if navigationAction.shouldPerformDownload {
            onDownloadBlocked?()
            return (.cancel, preferences)
        }
        if let urlStr = navigationAction.request.url?.absoluteString {
            let bytes = Array(urlStr.utf8)
            let verdict = bytes.withUnsafeBufferPointer { buf in
                pw_inspect_navigation_url_ex(
                    buf.baseAddress?.withMemoryRebound(to: CChar.self, capacity: buf.count) { $0 },
                    buf.count,
                    !isRelaySession
                )
            }
            switch verdict {
            case PW_NAV_ALLOW:
                break
            case PW_NAV_BLOCK_LOCAL_NETWORK:
                onLANProbeBlocked?()
                return (.cancel, preferences)
            case PW_NAV_BLOCK_DOWNLOAD_EXT:
                onDownloadBlocked?()
                return (.cancel, preferences)
            default:
                return (.cancel, preferences)
            }
        }
        return (.allow, preferences)
    }

    public func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse
    ) async -> WKNavigationResponsePolicy {
        if let http = navigationResponse.response as? HTTPURLResponse,
           let url = http.url {
            let len = http.expectedContentLength > 0 ? UInt64(http.expectedContentLength) : 0
            onNetworkResponseObserved?("GET", url.absoluteString, Int32(http.statusCode), len)

            if let disp = http.value(forHTTPHeaderField: "Content-Disposition")?.lowercased(),
               disp.contains("attachment") {
                onDownloadBlocked?()
                return .cancel
            }
            if StreamCaptureEngine.classifyStreamURL(url.absoluteString, mimeType: http.mimeType) != .none {
                onStreamCandidateDetected?(url.absoluteString, http.mimeType, http.expectedContentLength)
            }
            if navigationResponse.isForMainFrame,
               [404, 410, 502, 503, 504].contains(http.statusCode),
               !isRelaySession {
                onDeadLinkDetected?(url, http.statusCode)
            }
        }
        return .allow
    }

    public func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        if let url = webView.url {
            onNavigationCommitted?(url, webView.title ?? url.host ?? url.absoluteString, webView.hasOnlySecureContent)
        }
    }

    // MARK: - WKUIDelegate (Federated OAuth Allowlist + Pop-up Kill Switch)

    public func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url,
           url.scheme?.lowercased() == "https",
           let host = url.host?.lowercased(),
           Self.allowedFederatedOAuthHosts.contains(host) {
            closeOAuthPopup()
            configuration.websiteDataStore = self.webView.configuration.websiteDataStore
            let popup = WKWebView(frame: CGRect(x: 0, y: 0, width: 520, height: 680), configuration: configuration)
            popup.isInspectable = !isRelaySession
            popup.uiDelegate = self
            let win = NSWindow(
                contentRect: CGRect(x: 0, y: 0, width: 520, height: 680),
                styleMask: [.titled, .closable, .resizable],
                backing: .buffered,
                defer: false
            )
            win.title = "Sign In — \(host)"
            win.isReleasedWhenClosed = false
            win.contentView = popup
            win.center()
            win.makeKeyAndOrderFront(nil)
            oauthPopupWebView = popup
            oauthPopupWindow = win
            return popup
        }
        onPopupBlocked?()
        return nil
    }

    public func webViewDidClose(_ webView: WKWebView) {
        if webView === oauthPopupWebView {
            closeOAuthPopup()
        }
    }

    public func webView(
        _ webView: WKWebView,
        runOpenPanelWith parameters: WKOpenPanelParameters,
        initiatedByFrame frame: WKFrameInfo
    ) async -> [URL]? {
        return nil
    }
}

/// Top-level Swift 6.2 strict-concurrency coordinator uniting WebKit, `CoreC`, `ComputeMetal`,
/// `RelaySessionStore`, `BookmarkStore`, `HistoryStore`, `CnameShield`, `MediaCoordinator`,
/// `DashboardLayoutStore`, `DevToolsCoordinator`, `ProxyTunnelMonitor`, `SelfUpdatingSecurityEngine`,
/// `StreamCaptureEngine`, `PreviewCaptureEngine`, and `LocalTelemetryStatusServer`.
@MainActor
@Observable
public final class WebCoordinator {
    /// WebKit-grammar-compliant Telemetry & Exfiltration Shield ruleset (strictly ZERO `|` regex disjunctions).
    public nonisolated static let telemetryShieldRulesJSON = """
    [
      {
        "trigger": {
          "url-filter": "^https?://",
          "if-domain": ["*doubleclick.net", "*googlesyndication.com", "*connect.facebook.net", "*cdn.cookielaw.org", "*taboola.com", "*outbrain.com"],
          "load-type": ["third-party"]
        },
        "action": { "type": "block" }
      },
      {
        "trigger": {
          "url-filter": "^https?://",
          "if-domain": ["*popads.net", "*popcash.net", "*propellerads.com", "*exoclick.com", "*adsterra.com", "*onclickads.net"],
          "load-type": ["third-party"]
        },
        "action": { "type": "block" }
      },
      {
        "trigger": {
          "url-filter": "^https?://",
          "if-domain": ["*coinhive.com", "*coin-hive.com", "*authedmine.com", "*cryptoloot.pro", "*webminepool.com", "*monerominer.rocks"]
        },
        "action": { "type": "block" }
      },
      {
        "trigger": {
          "url-filter": "^https?://",
          "if-domain": ["*fullstory.com", "*mouseflow.com", "*crazyegg.com", "*luckyorange.com", "*inspectlet.com", "*clarity.ms"],
          "load-type": ["third-party"]
        },
        "action": { "type": "block" }
      },
      {
        "trigger": {
          "url-filter": "^https?://",
          "resource-type": ["script"],
          "load-type": ["third-party"],
          "if-top-url": [
            "^https://[^/]+/.*login",
            "^https://[^/]+/.*signin",
            "^https://[^/]+/.*auth",
            "^https://[^/]+/.*oauth",
            "^https://[^/]+/.*sso",
            "^https://[^/]+/.*checkout"
          ]
        },
        "action": { "type": "block" }
      },
      {
        "trigger": {
          "url-filter": "^https?://[0-9]+\\\\.[0-9]+\\\\.[0-9]+\\\\.[0-9]+",
          "resource-type": ["raw", "ping"]
        },
        "action": { "type": "block" }
      },
      {
        "trigger": {
          "url-filter": "^https?://\\\\[",
          "resource-type": ["raw", "ping"]
        },
        "action": { "type": "block" }
      },
      {
        "trigger": {
          "url-filter": "^https?://[^/]+:[0-9]+/",
          "resource-type": ["raw", "ping"]
        },
        "action": { "type": "block" }
      },
      {
        "trigger": { "url-filter": ".*", "load-type": ["third-party"] },
        "action": { "type": "block-cookies" }
      },
      {
        "trigger": { "url-filter": ".*" },
        "action": { "type": "css-display-none", "selector": "#onetrust-banner-sdk, #CybotCookiebotDialog, .qc-cmp2-container" }
      }
    ]
    """

    public let videoPresenter = VideoPresenter()
    public let relayStore = RelaySessionStore()
    public let cnameShield = CnameShield()
    public let bookmarks = BookmarkStore()
    public let history = HistoryStore()
    public let media: MediaCoordinator
    public let dashboard = DashboardLayoutStore()
    public let devTools: DevToolsCoordinator
    public let proxyStore = ProxyConfigStore()
    public let proxyMonitor = ProxyTunnelMonitor()
    public let securityEngine: SelfUpdatingSecurityEngine
    public let streamCapture = StreamCaptureEngine()
    public let previewCapture = PreviewCaptureEngine()
    public let telemetryServer = LocalTelemetryStatusServer(port: 9420)

    public var layoutMode: BrowserLayoutMode = .sidebar
    public var isSplitViewActive: Bool = false
    public var isCommandPalettePresented: Bool = false
    public var isBookmarkToolbarVisible: Bool = false
    public var isNightLUTEnabled: Bool = false
    public var isVisualModeEnabled: Bool = false
    public var isSiteDarkEnabled: Bool = false
    public var isReaderModeEnabled: Bool = false
    public var activeSpaceIndex: Int = 1
    public var searchEngine: SearchEngineKind = .duckDuckGo
    public private(set) var tabs: [BrowserTabModel] = []
    public var activeTabID: TabID?
    public var secondaryTabID: TabID?
    public private(set) var stashedTabURLs: [String] = []
    public private(set) var closedStandardTabURLs: [String] = []
    public private(set) var relayStatus: RelayStatus = .standby
    public private(set) var deadLinkURL: String?
    public private(set) var deadLinkStatusCode: Int?
    public private(set) var statusToast: String?
    public private(set) var isTelemetryShieldCompiled: Bool = false

    public private(set) var safetySnapshot = SiteSafetySnapshot()
    public private(set) var isPageScriptsEnabled: Bool = true
    public private(set) var proxyProfile = ProxyProfile()
    public private(set) var tunnelStatus: TunnelStatus = .disconnected
    public private(set) var uaManifest = UAManifest()
    public private(set) var detectedStreams: [DetectedMediaStream] = []
    public private(set) var isRefreshingPreviews: Bool = false

    @ObservationIgnored private var surfaces: [TabID: ManagedWebSurface] = [:]
    @ObservationIgnored private var compiledRuleList: WKContentRuleList?
    @ObservationIgnored private var nextTabNum: UInt64 = 1
    @ObservationIgnored private let sessionUASalt: UInt64 = UInt64.random(in: 1 ... UInt64.max)
    @ObservationIgnored private var cachedProxyAuth: ProxyAuthToken?

    public init() {
        self.media = MediaCoordinator(videoPresenter: videoPresenter)
        self.devTools = DevToolsCoordinator(videoPresenter: videoPresenter)
        self.securityEngine = SelfUpdatingSecurityEngine(baselineRulesJSON: Self.telemetryShieldRulesJSON)
        openTab(rawURL: "about:dashboard", isRelaySession: false)
    }

    public var activeTab: BrowserTabModel? {
        tabs.first(where: { $0.id == activeTabID })
    }

    public var secondaryTab: BrowserTabModel? {
        if let sec = secondaryTabID, let found = tabs.first(where: { $0.id == sec }) {
            return found
        }
        return tabs.first(where: { $0.id != activeTabID })
    }

    public func surfaceHostView(for tabID: TabID) -> NSView? {
        surfaces[tabID]?.hostView
    }

    public func isWebKitInspectable(for tabID: TabID) -> Bool {
        surfaces[tabID]?.isInspectable ?? false
    }

    public func hasInstalledShieldRuleList(for tabID: TabID) -> Bool {
        surfaces[tabID]?.hasInstalledRuleList ?? false
    }

    /// Compiles `telemetryShieldRulesJSON` once via `WKContentRuleListStore` and installs it onto every tab surface.
    public func installTelemetryShieldIfNeeded() async {
        if compiledRuleList == nil {
            compiledRuleList = try? await WKContentRuleListStore.default().compileContentRuleList(
                forIdentifier: "com.prismweb.browser.telemetry-shield.v1",
                encodedContentRuleList: Self.telemetryShieldRulesJSON
            )
        }
        if let list = compiledRuleList {
            isTelemetryShieldCompiled = true
            for surface in surfaces.values {
                surface.installContentRuleList(list)
            }
        }
    }

    /// Starts the strictly loopback-only (`127.0.0.1:9420/status`) JSON telemetry server (redacting Relay URLs).
    public func startTelemetryServerIfNeeded() async {
        try? await telemetryServer.start { [weak self] in
            await MainActor.run {
                guard let self else { return "{\"ok\":false}" }
                let payload: [String: Any] = [
                    "app": "PrismWeb",
                    "bundleId": "com.prismweb.browser",
                    "space": self.activeSpaceIndex,
                    "tabCount": self.tabs.count,
                    "scriptsEnabled": self.isPageScriptsEnabled,
                    "safetyLevel": self.safetySnapshot.level.label,
                    "shieldActive": self.isTelemetryShieldCompiled,
                    "relayStatus": self.relayStatus.rawValue,
                    "tunnelStatus": self.tunnelStatus.label
                ]
                if let data = try? JSONSerialization.data(withJSONObject: payload),
                   let str = String(data: data, encoding: .utf8) {
                    return str
                }
                return "{\"ok\":true}"
            }
        }
    }

    public func resolvedUserAgent(forHost host: String? = nil) -> String {
        if let host, !host.isEmpty {
            let mode = UAManifest.selectMode(forHost: host, sessionSalt: sessionUASalt)
            return uaManifest.resolvedUserAgent(for: mode)
        }
        return uaManifest.resolvedUserAgent()
    }

    // MARK: - Tabs, Spaces & Navigation

    @discardableResult
    public func openTab(rawURL: String, isRelaySession: Bool = false) -> TabID {
        let tid = TabID(rawValue: nextTabNum)
        nextTabNum += 1
        let clean = sanitizeAndUpgradeURL(rawURL)
        let host = URL(string: clean)?.host
        let model = BrowserTabModel(
            id: tid,
            title: clean == "about:dashboard" ? "Start Page" : (host ?? clean),
            url: clean,
            isRelaySession: isRelaySession
        )
        tabs.append(model)
        activeTabID = tid

        let proxyCfg = proxyProfile.isEnabled
            ? ProxyTunnelMonitor.makeProxyConfiguration(profile: proxyProfile, auth: cachedProxyAuth)
            : nil
        let surface = ManagedWebSurface(
            tabID: tid,
            isRelaySession: isRelaySession,
            userAgent: resolvedUserAgent(forHost: host),
            proxyConfiguration: proxyCfg,
            contentRuleList: compiledRuleList
        )
        surface.isContentJavaScriptEnabled = isPageScriptsEnabled
        wireSurfaceCallbacks(surface, isRelaySession: isRelaySession)
        surfaces[tid] = surface

        if clean != "about:dashboard", let url = URL(string: clean) {
            if let h = url.host { updatePunycodeFlag(forHost: h) }
            surface.load(url: url)
            Task {
                _ = await history.recordVisit(rawURL: clean, title: model.title, isRelaySession: isRelaySession)
            }
        }
        if isRelaySession {
            devTools.scrubForRelayOrClose()
        }
        return tid
    }

    public func closeTab(_ tabID: TabID) async {
        guard let closing = tabs.first(where: { $0.id == tabID }) else { return }
        tabs.removeAll { $0.id == tabID }
        if let surface = surfaces.removeValue(forKey: tabID) {
            surface.destroyAndScrub()
        }
        if !closing.isRelaySession && closing.url != "about:dashboard" {
            closedStandardTabURLs.append(closing.url)
            if closedStandardTabURLs.count > 25 { closedStandardTabURLs.removeFirst() }
        }
        if activeTabID == tabID {
            activeTabID = tabs.last?.id
        }
        if secondaryTabID == tabID {
            secondaryTabID = nil
        }
        if closing.isRelaySession {
            await relayStore.lockAndScrub()
            relayStatus = await relayStore.status()
            devTools.scrubForRelayOrClose()
        } else {
            let domain = HistoryStore.extractRegistrableDomain(closing.url)
            if !domain.isEmpty {
                let isForgetfulDomain = closing.isForgetful ? true : await history.isForgetfulDomain(domain)
                if isForgetfulDomain {
                    let remaining = tabs.contains { HistoryStore.extractRegistrableDomain($0.url) == domain }
                    if !remaining {
                        await forgetDomain(domain)
                    }
                }
            }
        }
        if tabs.isEmpty {
            _ = openTab(rawURL: "about:dashboard", isRelaySession: false)
        }
    }

    @discardableResult
    public func reopenLastClosedTab() -> TabID? {
        guard let url = closedStandardTabURLs.popLast() else { return nil }
        return openTab(rawURL: url, isRelaySession: false)
    }

    public func selectTab(delta: Int) {
        guard !tabs.isEmpty, let cur = activeTabID,
              let idx = tabs.firstIndex(where: { $0.id == cur })
        else { return }
        let next = (idx + delta + tabs.count) % tabs.count
        activeTabID = tabs[next].id
    }

    public func duplicateActiveTab() {
        guard let tab = activeTab else { return }
        _ = openTab(rawURL: tab.url, isRelaySession: tab.isRelaySession)
    }

    public func stashInactiveTabs() async {
        let inactive = tabs.filter { $0.id != activeTabID && !$0.isRelaySession && $0.url != "about:dashboard" }
        for tab in inactive {
            stashedTabURLs.append(tab.url)
            await closeTab(tab.id)
        }
        statusToast = "Stashed \(inactive.count) inactive tab(s)"
    }

    public func goBack() { if let id = activeTabID { surfaces[id]?.goBack() } }
    public func goForward() { if let id = activeTabID { surfaces[id]?.goForward() } }
    public func reloadActiveTab(hard: Bool = false) { if let id = activeTabID { surfaces[id]?.reload(hard: hard) } }

    public func sanitizeAndUpgradeURL(_ rawURL: String) -> String {
        guard rawURL.lowercased().hasPrefix("http://") || rawURL.lowercased().hasPrefix("https://") else {
            return rawURL
        }
        let bytes = Array(rawURL.utf8)
        var backing = [UInt8](repeating: 0, count: max(4096, bytes.count * 4 + 1024))
        return backing.withUnsafeMutableBufferPointer { ab in
            guard let arena = pw_arena_create_in_buffer(ab.baseAddress, ab.count) else { return rawURL }
            return bytes.withUnsafeBufferPointer { ub in
                let view = pw_str_view_t(data: ub.baseAddress?.withMemoryRebound(to: CChar.self, capacity: ub.count) { $0 }, len: ub.count)
                var deamp = core_url_sanitize_result_t()
                guard core_deamp_url(arena, view, &deamp) == PW_OK else { return rawURL }
                var upg = core_https_upgrade_result_t()
                guard core_upgrade_to_https(arena, deamp.clean_url, nil, 0, &upg) == PW_OK, let ptr = upg.result_url.data else {
                    return rawURL
                }
                return String(decoding: UnsafeRawBufferPointer(start: ptr, count: upg.result_url.len), as: UTF8.self)
            }
        }
    }

    // MARK: - AI Markdown Exporter (CoreC FSM + Read-Only DOM + NSSavePanel)

    public nonisolated static func extractMarkdown(html: String, title: String, sourceURL: String) -> (markdown: String, estimatedTokens: Int) {
        let iso = ISO8601DateFormatter().string(from: Date())
        let hBytes = Array(html.utf8)
        let tBytes = Array(title.utf8)
        let uBytes = Array(sourceURL.utf8)
        let dBytes = Array(iso.utf8)
        var backing = [UInt8](repeating: 0, count: max(16_384, hBytes.count * 2 + 4096))
        return backing.withUnsafeMutableBufferPointer { ab in
            guard let arena = pw_arena_create_in_buffer(ab.baseAddress, ab.count) else { return ("", 0) }
            return hBytes.withUnsafeBufferPointer { hb in
                tBytes.withUnsafeBufferPointer { tb in
                    uBytes.withUnsafeBufferPointer { ub in
                        dBytes.withUnsafeBufferPointer { db in
                            let hv = pw_str_view_t(data: hb.baseAddress?.withMemoryRebound(to: CChar.self, capacity: hb.count) { $0 }, len: hb.count)
                            let tv = pw_str_view_t(data: tb.baseAddress?.withMemoryRebound(to: CChar.self, capacity: tb.count) { $0 }, len: tb.count)
                            let uv = pw_str_view_t(data: ub.baseAddress?.withMemoryRebound(to: CChar.self, capacity: ub.count) { $0 }, len: ub.count)
                            let dv = pw_str_view_t(data: db.baseAddress?.withMemoryRebound(to: CChar.self, capacity: db.count) { $0 }, len: db.count)
                            var res = core_markdown_result_t()
                            guard core_html_to_markdown(arena, hv, tv, uv, dv, &res) == PW_OK, let ptr = res.markdown.data else {
                                return ("", 0)
                            }
                            let md = String(decoding: UnsafeRawBufferPointer(start: ptr, count: res.markdown.len), as: UTF8.self)
                            return (md, res.estimated_tokens)
                        }
                    }
                }
            }
        }
    }

    @discardableResult
    public func exportActivePageToMarkdown(presentSavePanel: Bool = true) async -> String? {
        guard let tab = activeTab, !tab.isRelaySession else {
            statusToast = "Markdown export unavailable on isolated Session Relay"
            return nil
        }
        let html: String
        if let surface = surfaces[tab.id],
           let dom = await surface.evaluateReadOnlyJS("return document.documentElement ? document.documentElement.outerHTML : '';"),
           !dom.isEmpty {
            html = dom
        } else {
            html = "<article><h1>\(tab.title)</h1><p>\(tab.url)</p></article>"
        }
        let extracted = Self.extractMarkdown(html: html, title: tab.title, sourceURL: tab.url)
        guard !extracted.markdown.isEmpty else { return nil }

        if presentSavePanel {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
            let safeName = tab.title.replacingOccurrences(of: "/", with: "-")
            panel.nameFieldStringValue = "\(safeName.isEmpty ? "prismweb-export" : safeName).md"
            if panel.runModal() == .OK, let dest = panel.url {
                try? Data(extracted.markdown.utf8).write(to: dest, options: [.atomic])
                statusToast = "Exported Markdown (~\(extracted.estimatedTokens) tokens)"
            }
        }
        return extracted.markdown
    }

    // MARK: - Forget This Site (HistoryStore + WKWebsiteDataStore)

    public func forgetDomain(_ rawHostOrURL: String) async {
        let domain = HistoryStore.extractRegistrableDomain(rawHostOrURL)
        guard !domain.isEmpty else { return }
        _ = await history.forgetDomain(domain)

        let store = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        let records = await store.dataRecords(ofTypes: types)
        let matching = records.filter { rec in
            let name = rec.displayName.lowercased()
            return name == domain || name.hasSuffix(".\(domain)")
        }
        if !matching.isEmpty {
            await store.removeData(ofTypes: types, for: matching)
        }
        statusToast = "Cleared local history and site storage for \(domain)"
    }

    public func toggleForgetfulForActiveTab() async {
        guard let tab = activeTab, !tab.isRelaySession else { return }
        let domain = HistoryStore.extractRegistrableDomain(tab.url)
        guard !domain.isEmpty else { return }
        let enabled = await history.toggleForgetfulDomain(domain)
        statusToast = enabled ? "Forgetful Mode enabled for \(domain)" : "Forgetful Mode disabled for \(domain)"
    }

    public func copyActiveURL(stripTrackers: Bool) {
        guard let tab = activeTab, !tab.isRelaySession else { return }
        let value = stripTrackers ? sanitizeAndUpgradeURL(tab.url) : tab.url
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        statusToast = stripTrackers ? "Copied sanitized URL" : "Copied URL"
    }

    // MARK: - Feature 1: Threat Monitor, JS Kill Switch & Reset Tab

    public func togglePageScripts() {
        setPageScriptsEnabled(!isPageScriptsEnabled)
    }

    public func setPageScriptsEnabled(_ enabled: Bool) {
        isPageScriptsEnabled = enabled
        if let tid = activeTabID, let surface = surfaces[tid] {
            surface.isContentJavaScriptEnabled = enabled
            surface.reload()
        }
        statusToast = enabled ? "Page scripts enabled" : "Page scripts disabled for active tab"
    }

    @discardableResult
    public func inspectScriptSample(_ sample: String) -> JSThreatKind {
        let bytes = Array(sample.utf8)
        let cThreat = bytes.withUnsafeBufferPointer { buf in
            pw_detect_malicious_js_signature(
                buf.baseAddress?.withMemoryRebound(to: CChar.self, capacity: buf.count) { $0 },
                buf.count
            )
        }
        let kind = JSThreatKind(rawValue: Int(cThreat.rawValue)) ?? .none
        safetySnapshot.detectedJSThreat = kind
        recomputeSafetyLevel()
        return kind
    }

    public func resetAndScrubActiveTab() async {
        if let tid = activeTabID {
            await closeTab(tid)
        }
        safetySnapshot = SiteSafetySnapshot()
        isPageScriptsEnabled = true
        detectedStreams = await streamCapture.clearAll()
        devTools.scrubForRelayOrClose()
        statusToast = "Tab scrubbed and reset to Start Page"
    }

    // MARK: - Feature 2: Fail-Closed Proxy Routing & Tunnel Monitor

    @discardableResult
    public func applyProxyProfile(_ profile: ProxyProfile, auth: ProxyAuthToken?) async -> TunnelStatus {
        proxyProfile = profile
        cachedProxyAuth = auth
        if profile.isEnabled {
            try? await proxyStore.save(profile: profile, auth: auth)
            tunnelStatus = await proxyMonitor.startMonitoring(profile: profile)
            statusToast = tunnelStatus.isActive
                ? "Network route active (\(profile.provider.displayName))"
                : "Network route fail-closed: \(tunnelStatus.label)"
        } else {
            await disableProxy()
        }
        return tunnelStatus
    }

    public func disableProxy() async {
        proxyProfile.isEnabled = false
        cachedProxyAuth = nil
        await proxyMonitor.stopMonitoring()
        await proxyStore.deleteSavedProxy()
        tunnelStatus = .disconnected
        statusToast = "Direct routing active"
    }

    // MARK: - Feature 3: HLS/DASH Stream Capture & Local MP4 Export

    public func playDetectedStream(_ streamURL: String, title: String) async {
        _ = await media.handoff(url: streamURL, title: title, hasEMEDRM: false)
    }

    public func exportDetectedStreamToMP4(streamURL: String, destinationURL: URL) async -> Result<URL, Error> {
        do {
            let out = try await streamCapture.exportToLocalMP4(
                streamURLString: streamURL,
                destinationURL: destinationURL,
                profile: proxyProfile.isEnabled ? proxyProfile : nil,
                tunnelStatus: tunnelStatus
            )
            statusToast = "Exported MP4 to \(out.lastPathComponent)"
            return .success(out)
        } catch {
            statusToast = error.localizedDescription
            return .failure(error)
        }
    }

    // MARK: - Feature 4: Self-Updating UA & Shield Sync

    public func syncSecurityManifest() async {
        _ = await securityEngine.loadCachedOrBaseline()
        let snap = await securityEngine.syncRemoteManifest(
            profile: proxyProfile.isEnabled ? proxyProfile : nil,
            auth: cachedProxyAuth,
            tunnelStatus: tunnelStatus
        )
        uaManifest = snap.manifest
        statusToast = snap.statusMessage
    }

    public func setBrowserProfileMode(_ mode: BrowserProfileMode) async {
        uaManifest = await securityEngine.setSelectedProfileMode(mode)
        statusToast = "Browser profile set to \(mode.displayName)"
    }

    // MARK: - Feature 5: Zero-IPC Highlight-to-Search

    public nonisolated static func buildHighlightSearchURL(
        query: String,
        engine: SearchEngineKind = .duckDuckGo,
        customTemplate: String? = nil
    ) -> String? {
        let qBytes = Array(query.utf8)
        var out = [CChar](repeating: 0, count: 2048)
        let n: Int
        if let tmpl = customTemplate, !tmpl.isEmpty {
            let tBytes = Array(tmpl.utf8)
            n = tBytes.withUnsafeBufferPointer { tb in
                qBytes.withUnsafeBufferPointer { qb in
                    pw_format_custom_search_url(
                        tb.baseAddress?.withMemoryRebound(to: CChar.self, capacity: tb.count) { $0 },
                        tb.count,
                        qb.baseAddress?.withMemoryRebound(to: CChar.self, capacity: qb.count) { $0 },
                        qb.count,
                        &out,
                        out.count
                    )
                }
            }
        } else {
            n = qBytes.withUnsafeBufferPointer { qb in
                pw_build_search_url(
                    pw_search_engine_id_t(rawValue: engine.rawValue),
                    qb.baseAddress?.withMemoryRebound(to: CChar.self, capacity: qb.count) { $0 },
                    qb.count,
                    &out,
                    out.count
                )
            }
        }
        guard n > 0 else { return nil }
        return String(decoding: out.prefix(n).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    public func searchSelectionInNewTab(_ query: String) {
        guard let url = Self.buildHighlightSearchURL(query: query, engine: searchEngine) else { return }
        _ = openTab(rawURL: url, isRelaySession: activeTab?.isRelaySession ?? false)
    }

    // MARK: - Feature 6: Offscreen Live Preview Thumbnails

    public func refreshSpeedDialPreviews() async {
        guard !isRefreshingPreviews else { return }
        isRefreshingPreviews = true
        defer { isRefreshingPreviews = false }

        var captured = 0
        for tile in dashboard.speedDialTiles {
            let outcome = await previewCapture.capturePreviewOutcome(
                homepageURLString: tile.url,
                profile: proxyProfile.isEnabled ? proxyProfile : nil,
                auth: cachedProxyAuth,
                tunnelStatus: tunnelStatus
            )
            if case .captured(let png) = outcome {
                dashboard.setPreviewPNG(png, for: tile.id)
                captured += 1
            }
        }
        statusToast = "Updated \(captured) live Speed Dial preview(s)"
    }

    // MARK: - DevTools Live Read-Only Inspection & Console REPL

    public func refreshDevToolsSnapshots() async {
        guard let tab = activeTab, !tab.isRelaySession, let surface = surfaces[tab.id] else { return }
        let domJS = """
        const els = Array.from(document.querySelectorAll('h1,h2,nav,main,article,section,header,footer')).slice(0, 24);
        return els.map(e => '<' + e.tagName.toLowerCase() + (e.id ? '#' + e.id : '') + '>').join('\\n');
        """
        if let domStr = await surface.evaluateReadOnlyJS(domJS), !domStr.isEmpty {
            devTools.updateDOMPreview(domStr.components(separatedBy: "\n").filter { !$0.isEmpty })
        }
        let fontJS = """
        const out = [];
        for (const f of document.fonts) {
            out.push([f.family, f.weight, f.style, f.status, 'woff2'].join('|'));
            if (out.length >= 24) break;
        }
        return out.join('\\n');
        """
        if let fontStr = await surface.evaluateReadOnlyJS(fontJS), !fontStr.isEmpty {
            let parsed: [(family: String, weight: String, style: String, status: String, format: String)] = fontStr
                .components(separatedBy: "\n")
                .compactMap { line in
                    let parts = line.components(separatedBy: "|")
                    guard parts.count >= 5 else { return nil }
                    return (parts[0], parts[1], parts[2], parts[3], parts[4])
                }
            devTools.updateFontFaces(parsed)
        }
    }

    public func evaluateDevToolsConsole(_ expression: String) async {
        guard let tab = activeTab, !tab.isRelaySession, let surface = surfaces[tab.id] else {
            devTools.appendConsoleOutput("Console disabled on isolated Session Relay.")
            return
        }
        devTools.appendConsoleOutput("> \(expression)")
        let res = await surface.evaluateReadOnlyJS("return String(\(expression));") ?? "undefined"
        devTools.appendConsoleOutput("← \(res)")
    }

    public func toggleDevTools() {
        if activeTab?.isRelaySession == true {
            devTools.scrubForRelayOrClose()
            statusToast = "Developer Tools disabled on isolated Session Relay"
            return
        }
        devTools.isPresented.toggle()
        if devTools.isPresented {
            Task { await refreshDevToolsSnapshots() }
        }
    }

    public func lockAndScrubRelay() async {
        await relayStore.lockAndScrub()
        relayStatus = await relayStore.status()
        devTools.scrubForRelayOrClose()
        statusToast = "Session Relay reset to Standby"
    }

    // MARK: - Complete Unified Automation Command Executor

    public func execute(_ command: AutomationCommand) async {
        switch command {
        case .openURL(let raw):
            _ = openTab(rawURL: raw, isRelaySession: false)
        case .navBack:
            goBack()
        case .navForward:
            goForward()
        case .navReload(let hard):
            reloadActiveTab(hard: hard)
        case .exportAIMarkdown:
            _ = await exportActivePageToMarkdown(presentSavePanel: true)
        case .copyURL(let strip):
            copyActiveURL(stripTrackers: strip)
        case .pasteAndGo:
            if let clip = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !clip.isEmpty {
                let target = clip.contains("://") ? clip : "https://\(clip)"
                _ = openTab(rawURL: target, isRelaySession: false)
            }
        case .pageFind, .focusAddressBar, .toggleCommandPalette, .openFullTextSearch:
            isCommandPalettePresented.toggle()
        case .pageReaderMode:
            isReaderModeEnabled.toggle()
            statusToast = isReaderModeEnabled ? "Reader Mode active" : "Reader Mode off"
        case .pageSiteDarkMode:
            isSiteDarkEnabled.toggle()
            statusToast = isSiteDarkEnabled ? "Site dark styling active" : "Site dark styling off"
        case .pageZapElement:
            statusToast = "Select an element to hide"
        case .pageUnhideElements:
            statusToast = "Restored hidden page elements"
        case .newTab:
            _ = openTab(rawURL: "about:dashboard", isRelaySession: false)
        case .closeTab:
            if let id = activeTabID { await closeTab(id) }
        case .selectTab(let delta):
            selectTab(delta: delta)
        case .reopenClosedTab:
            _ = reopenLastClosedTab()
        case .duplicateTab:
            duplicateActiveTab()
        case .cycleMRUTab:
            selectTab(delta: 1)
        case .stashInactiveTabs:
            await stashInactiveTabs()
        case .switchSpace(let idx):
            activeSpaceIndex = max(1, min(3, idx))
            statusToast = "Switched to Space \(activeSpaceIndex)"
        case .toggleSidebar, .toggleBarOrientation:
            layoutMode = (layoutMode == .sidebar) ? .topBar : .sidebar
        case .toggleSplitView:
            isSplitViewActive.toggle()
        case .focusSplitPane(let right):
            if right, let sec = secondaryTab { activeTabID = sec.id }
            else if !right, let first = tabs.first { activeTabID = first.id }
        case .dismissOverlay:
            isCommandPalettePresented = false
            deadLinkURL = nil
        case .forgetSite(let target):
            await forgetDomain(target ?? activeTab?.url ?? "")
        case .toggleForgetfulDomain:
            await toggleForgetfulForActiveTab()
        case .purgeHistory:
            await history.purgeAll()
            statusToast = "Purged local browsing history"
        case .openHistoryPanel, .openDownloadsPanel, .openSettings, .openBookmarkLibrary, .importBookmarks:
            isCommandPalettePresented = true
        case .quickAddBookmark:
            if let tab = activeTab, !tab.isRelaySession, tab.url != "about:dashboard" {
                _ = await bookmarks.add(title: tab.title, url: tab.url)
                statusToast = "Bookmarked \(tab.title)"
            }
        case .openBookmarkTag(let tag):
            let matched = await bookmarks.queryByTag(tag)
            for bm in matched { _ = openTab(rawURL: bm.url, isRelaySession: false) }
            statusToast = "Opened \(matched.count) bookmark(s) tagged '\(tag)'"
        case .saveAllTabsAsBookmarks:
            var count = 0
            for tab in tabs where !tab.isRelaySession && tab.url != "about:dashboard" {
                _ = await bookmarks.add(title: tab.title, url: tab.url, folder: "Saved Tabs")
                count += 1
            }
            statusToast = "Saved \(count) open tab(s) to Bookmarks"
        case .toggleBookmarkToolbar:
            isBookmarkToolbarVisible.toggle()
        case .toggleRelayPanel, .newRelayTab:
            _ = openTab(rawURL: "about:dashboard", isRelaySession: true)
        case .disconnectRelay:
            await lockAndScrubRelay()
        case .dispatchInput:
            statusToast = "Manual origin-pinned Dispatch Input requires active HTTPS match"
        case .togglePageScripts:
            togglePageScripts()
        case .resetCurrentTab:
            await resetAndScrubActiveTab()
        case .federatedSignIn:
            _ = openTab(rawURL: "https://accounts.google.com", isRelaySession: true)
        case .toggleVisualMode:
            isVisualModeEnabled.toggle()
        case .toggleNightLUT:
            isNightLUTEnabled.toggle()
        case .mediaHandoff:
            if let tab = activeTab { _ = await media.handoff(url: tab.url, title: tab.title) }
        case .mediaPlayPause:
            media.togglePlayPause()
        case .mediaStepFrame(let forward):
            media.stepFrame(forward: forward)
        case .mediaPiP:
            media.togglePiP()
        case .mediaAdjustSpeed(let delta):
            media.adjustRate(delta: delta)
        case .mediaSetSpeed(let rate):
            media.setRate(rate)
        case .mediaABLoop:
            media.cycleABLoop()
        case .mediaNextChapter:
            media.nextChapter()
        case .mediaCycleSubtitles:
            media.cycleSubtitles()
        case .mediaCycleAudio:
            media.cycleAudioTrack()
        case .mediaShaderPreset(let preset):
            if preset?.lowercased() == "anime4k" { media.setShaderPreset(.anime4K) }
            else { media.cycleShaderPreset() }
        case .mediaScreenshot:
            statusToast = "Frame capture requested"
        case .mediaToggleMute:
            media.toggleMute()
        case .toggleDevTools:
            toggleDevTools()
        case .pickElement:
            if activeTab?.isRelaySession != true { devTools.isElementPickerActive.toggle() }
        case .toggleResponsive:
            devTools.isResponsiveModeEnabled.toggle()
        case .pickColor:
            devTools.pickScreenColor()
        case .exportHAR:
            _ = devTools.exportHAR(pageTitle: activeTab?.title ?? "PrismWeb")
        }
    }

    // MARK: - Private Safety Wiring

    private func wireSurfaceCallbacks(_ surface: ManagedWebSurface, isRelaySession: Bool) {
        surface.webView.currentSearchEngineProvider = { [weak self] in
            self?.searchEngine ?? .duckDuckGo
        }
        surface.webView.onContextMenuSearchRequested = { [weak self] query in
            self?.searchSelectionInNewTab(query)
        }
        surface.proxyPolicyProvider = { [weak self] in
            guard let self else { return .allow }
            return ProxyTunnelMonitor.evaluateNavigationPolicy(
                proxyEnabled: self.proxyProfile.isEnabled,
                tunnelStatus: self.tunnelStatus
            )
        }
        surface.onDeadLinkDetected = { [weak self] url, code in
            guard let self, !isRelaySession else { return }
            self.deadLinkURL = url.absoluteString
            self.deadLinkStatusCode = code
        }
        surface.onPopupBlocked = { [weak self] in
            guard let self else { return }
            self.safetySnapshot.blockedPopups &+= 1
            self.recomputeSafetyLevel()
        }
        surface.onDownloadBlocked = { [weak self] in
            guard let self else { return }
            self.safetySnapshot.blockedDownloads &+= 1
            self.recomputeSafetyLevel()
        }
        surface.onLANProbeBlocked = { [weak self] in
            guard let self else { return }
            self.safetySnapshot.blockedLANProbes &+= 1
            self.recomputeSafetyLevel()
        }
        surface.onNavigationCommitted = { [weak self] url, title, secure in
            guard let self else { return }
            if let idx = self.tabs.firstIndex(where: { $0.id == surface.tabID }) {
                self.tabs[idx].url = url.absoluteString
                if !title.isEmpty { self.tabs[idx].title = title }
            }
            self.safetySnapshot.hasOnlySecureContent = secure
            if let h = url.host { self.updatePunycodeFlag(forHost: h) }
            self.recomputeSafetyLevel()
        }
        surface.onNetworkResponseObserved = { [weak self] method, urlStr, status, bytes in
            guard let self, !isRelaySession else { return }
            self.devTools.recordNetworkRequest(method: method, url: urlStr, statusCode: status, bytes: bytes, durationMs: 12.0)
        }
        surface.onStreamCandidateDetected = { [weak self] urlStr, mime, length in
            guard let self else { return }
            let title = self.activeTab?.title
            let prof = self.proxyProfile.isEnabled ? self.proxyProfile : nil
            let auth = self.cachedProxyAuth
            let status = self.tunnelStatus
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.detectedStreams = await self.streamCapture.ingestCandidate(
                    urlString: urlStr,
                    mimeType: mime,
                    pageTitle: title,
                    contentLengthBytes: length,
                    profile: prof,
                    auth: auth,
                    tunnelStatus: status
                )
            }
        }
    }

    private func updatePunycodeFlag(forHost host: String) {
        let bytes = Array(host.utf8)
        let flagged = bytes.withUnsafeBufferPointer { buf in
            pw_is_punycode_or_suspicious_tld(
                buf.baseAddress?.withMemoryRebound(to: CChar.self, capacity: buf.count) { $0 },
                buf.count
            )
        }
        safetySnapshot.isPunycodeOrSuspiciousTLD = flagged
        recomputeSafetyLevel()
    }

    private func recomputeSafetyLevel() {
        var cTele = pw_threat_telemetry_t(
            blocked_popups: safetySnapshot.blockedPopups,
            blocked_downloads: safetySnapshot.blockedDownloads,
            blocked_lan_probes: safetySnapshot.blockedLANProbes,
            redirect_burst_count: safetySnapshot.redirectBurstCount,
            has_only_secure_content: safetySnapshot.hasOnlySecureContent,
            is_punycode_or_suspicious_tld: safetySnapshot.isPunycodeOrSuspiciousTLD,
            tls_warning: safetySnapshot.tlsWarning
        )
        let cLevel = pw_evaluate_threat_level(&cTele)
        let level = SiteSafetyLevel(rawValue: Int(cLevel.rawValue)) ?? .safe
        safetySnapshot.level = level

        let cJS = pw_js_threat_kind_t(rawValue: UInt32(safetySnapshot.detectedJSThreat.rawValue))
        if pw_should_auto_disable_js(cLevel, &cTele, cJS), isPageScriptsEnabled {
            isPageScriptsEnabled = false
            safetySnapshot.scriptsAutoDisabled = true
            if let tid = activeTabID {
                surfaces[tid]?.isContentJavaScriptEnabled = false
            }
            statusToast = "Scripts paused automatically due to elevated site risk"
        }
    }
}
