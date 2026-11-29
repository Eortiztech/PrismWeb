// SPDX-License-Identifier: MIT

import AppEngine
import AppKit
import SwiftUI
import UniformTypeIdentifiers

private struct OpaqueWebHostView: NSViewRepresentable {
    let hostView: NSView?

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        attach(hostView, into: container)
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        attach(hostView, into: container)
    }

    private func attach(_ target: NSView?, into container: NSView) {
        if let target, container.subviews.count == 1, container.subviews.first === target {
            return
        }
        for sub in container.subviews {
            sub.removeFromSuperview()
        }
        guard let target else { return }
        target.removeFromSuperview()
        target.frame = container.bounds
        target.autoresizingMask = [.width, .height]
        container.addSubview(target)
    }
}

public struct BrowserWindowView: View {
    let coordinator: WebCoordinator
    @Environment(\.openWindow) private var openWindow
    @State private var addressInput: String = ""
    @State private var paletteQuery: String = ""
    @State private var paletteBookmarks: [BookmarkItem] = []
    @State private var paletteHistory: [HistoryVisitItem] = []
    @State private var showSafetyPopover: Bool = false
    @State private var showStreamsPopover: Bool = false
    @State private var showRouteSheet: Bool = false

    @State private var routeProvider: ProxyProviderKind = .mullvad
    @State private var routeHost: String = ProxyProviderKind.mullvad.defaultHost
    @State private var routePort: String = "1080"
    @State private var routeProtocol: ProxyProtocolKind = .socks5
    @State private var routeUser: String = ""
    @State private var routeToken: String = ""
    @State private var routeEnabled: Bool = false

    public init(coordinator: WebCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        HStack(spacing: 0) {
            if coordinator.layoutMode == .sidebar {
                sidebarPane
                    .frame(width: 228)
                Divider()
            }

            VStack(spacing: 0) {
                toolbarStrip
                if coordinator.safetySnapshot.level != .safe {
                    safetyAlertBanner
                }
                if let deadURL = coordinator.deadLinkURL {
                    deadLinkBanner(deadURL)
                }
                Divider()

                if coordinator.devTools.isPresented && coordinator.devTools.dockMode == .bottom {
                    VSplitView {
                        mainContentArea
                            .frame(minHeight: 240)
                        DevToolsDrawerView(coordinator: coordinator)
                            .frame(minHeight: 220, idealHeight: 280)
                    }
                } else if coordinator.devTools.isPresented && coordinator.devTools.dockMode == .right {
                    HSplitView {
                        mainContentArea
                            .frame(minWidth: 360)
                        DevToolsDrawerView(coordinator: coordinator)
                            .frame(minWidth: 320, idealWidth: 420)
                    }
                } else {
                    mainContentArea
                }
            }
        }
        .sheet(isPresented: $showRouteSheet) {
            networkRouteSheet
        }
        .sheet(isPresented: Binding(
            get: { coordinator.isCommandPalettePresented },
            set: { coordinator.isCommandPalettePresented = $0 }
        )) {
            commandPaletteSheet
        }
    }

    private var sidebarPane: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("PrismWeb · S\(coordinator.activeSpaceIndex)")
                    .font(.headline)
                Spacer()
                Text(coordinator.relayStatus.rawValue)
                    .font(.caption2.monospaced())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.16), in: Capsule())
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)

            List(coordinator.tabs) { tab in
                HStack(spacing: 6) {
                    Image(systemName: tab.isRelaySession ? "antenna.radiowaves.left.and.right" : "globe")
                        .font(.caption)
                        .foregroundStyle(tab.isRelaySession ? Color.orange : Color.secondary)
                    Text(tab.title)
                        .lineLimit(1)
                    Spacer()
                    Button {
                        Task { await coordinator.closeTab(tab.id) }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    coordinator.activeTabID = tab.id
                }
                .listRowBackground(coordinator.activeTabID == tab.id ? Color.accentColor.opacity(0.18) : Color.clear)
            }
            .listStyle(.sidebar)

            HStack {
                Button {
                    openWindow(id: "bookmarks-library")
                } label: {
                    Image(systemName: "books.vertical")
                }
                .buttonStyle(.borderless)
                .help("Bookmarks Library (⇧⌘O)")

                Button {
                    openWindow(id: "history-manager")
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                }
                .buttonStyle(.borderless)
                .help("History Manager (⌘Y)")

                Spacer()

                Button {
                    _ = coordinator.openTab(rawURL: "about:dashboard", isRelaySession: false)
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.borderless)
                .help("New Tab (⌘T)")
            }
            .padding(10)
        }
    }

    private var toolbarStrip: some View {
        HStack(spacing: 6) {
            Button { coordinator.goBack() } label: { Image(systemName: "chevron.left") }
                .buttonStyle(.borderless)
                .help("Back (⌘[)")
            Button { coordinator.goForward() } label: { Image(systemName: "chevron.right") }
                .buttonStyle(.borderless)
                .help("Forward (⌘])")
            Button { coordinator.reloadActiveTab() } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless)
                .help("Reload (⌘R)")

            TextField("Search, URL, * bookmarks, or ^ history…", text: $addressInput)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    submitAddressBar(addressInput)
                }

            Button {
                Task { _ = await coordinator.exportActivePageToMarkdown(presentSavePanel: true) }
            } label: {
                Image(systemName: "cpu")
            }
            .buttonStyle(.borderless)
            .help("Export AI Markdown (⌥⌘E)")

            Button {
                Task { await coordinator.execute(.forgetSite(nil)) }
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help("Forget This Site (⌥⇧⌘⌫)")

            Button {
                showSafetyPopover.toggle()
            } label: {
                Label(coordinator.safetySnapshot.level.label, systemImage: coordinator.safetySnapshot.level.symbolName)
                    .font(.caption)
                    .foregroundStyle(safetyAccentColor)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .popover(isPresented: $showSafetyPopover) {
                safetyPopoverContent
            }

            Button {
                coordinator.togglePageScripts()
            } label: {
                Text(coordinator.isPageScriptsEnabled ? "JS: On" : "JS: Off")
                    .font(.caption.monospaced())
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Toggle Page Scripts")

            Button {
                routeProvider = coordinator.proxyProfile.provider
                routeHost = coordinator.proxyProfile.host
                routePort = "\(coordinator.proxyProfile.port)"
                routeProtocol = coordinator.proxyProfile.proxyProtocol
                routeEnabled = coordinator.proxyProfile.isEnabled
                showRouteSheet = true
            } label: {
                Label(coordinator.tunnelStatus.label, systemImage: coordinator.tunnelStatus.isActive ? "network.badge.shield.half.filled" : "network")
                    .font(.caption)
                    .lineLimit(1)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Configure Network Route")

            if !coordinator.detectedStreams.isEmpty {
                Button {
                    showStreamsPopover.toggle()
                } label: {
                    Label("\(coordinator.detectedStreams.count)", systemImage: "play.tv")
                        .font(.caption)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .popover(isPresented: $showStreamsPopover) {
                    streamsPopoverContent
                }
            }

            Button {
                coordinator.toggleDevTools()
            } label: {
                Image(systemName: "wrench.and.screwdriver")
            }
            .buttonStyle(.borderless)
            .help("Toggle Developer Tools (⌥⌘I)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private func submitAddressBar(_ raw: String) {
        let target = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return }
        if target.hasPrefix("* ") || target.hasPrefix("^ ") {
            paletteQuery = target
            coordinator.isCommandPalettePresented = true
            return
        }
        if target.contains("://") || (target.contains(".") && !target.contains(" ")) {
            let urlStr = target.contains("://") ? target : "https://\(target)"
            _ = coordinator.openTab(rawURL: urlStr, isRelaySession: false)
        } else {
            coordinator.searchSelectionInNewTab(target)
        }
    }

    private var safetyAccentColor: Color {
        switch coordinator.safetySnapshot.level {
        case .safe:     return .secondary
        case .caution:  return .orange
        case .critical: return .red
        }
    }

    private var safetyAlertBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: coordinator.safetySnapshot.level.symbolName)
                .foregroundStyle(safetyAccentColor)
            Text("Elevated site activity detected on this tab.")
                .font(.caption.weight(.medium))
            Spacer()
            if coordinator.isPageScriptsEnabled {
                Button("Disable Scripts") {
                    coordinator.setPageScriptsEnabled(false)
                }
                .controlSize(.small)
            }
            Button("Reset Tab") {
                Task { await coordinator.resetAndScrubActiveTab() }
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(safetyAccentColor.opacity(0.12))
    }

    private func deadLinkBanner(_ deadURL: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "clock.arrow.2.circlepath")
                .foregroundStyle(.secondary)
            Text("Page returned HTTP \(coordinator.deadLinkStatusCode ?? 404). Open an archived copy?")
                .font(.caption)
            Spacer()
            Button("Open Wayback Archive") {
                let archive = "https://web.archive.org/web/*/\(deadURL)"
                _ = coordinator.openTab(rawURL: archive, isRelaySession: false)
                Task { await coordinator.execute(.dismissOverlay) }
            }
            .controlSize(.small)
            Button("Dismiss") {
                Task { await coordinator.execute(.dismissOverlay) }
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.accentColor.opacity(0.10))
    }

    private var commandPaletteSheet: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Switch tabs, * bookmarks, ^ history, or enter URL…", text: $paletteQuery)
                .textFieldStyle(.roundedBorder)
                .onChange(of: paletteQuery) { _, next in
                    Task { await refreshPaletteResults(next) }
                }
                .onSubmit {
                    submitAddressBar(paletteQuery)
                    coordinator.isCommandPalettePresented = false
                }

            List {
                if paletteQuery.hasPrefix("* ") {
                    Section("Bookmarks") {
                        ForEach(paletteBookmarks) { bm in
                            Button("\(bm.title) — \(bm.url)") {
                                _ = coordinator.openTab(rawURL: bm.url, isRelaySession: false)
                                coordinator.isCommandPalettePresented = false
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else if paletteQuery.hasPrefix("^ ") {
                    Section("Local History") {
                        ForEach(paletteHistory) { visit in
                            Button("\(visit.title) — \(visit.cleanURL)") {
                                _ = coordinator.openTab(rawURL: visit.cleanURL, isRelaySession: false)
                                coordinator.isCommandPalettePresented = false
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else {
                    Section("Open Tabs") {
                        ForEach(coordinator.tabs.filter {
                            paletteQuery.isEmpty ||
                            $0.title.localizedCaseInsensitiveContains(paletteQuery) ||
                            $0.url.localizedCaseInsensitiveContains(paletteQuery)
                        }) { tab in
                            Button("\(tab.title) — \(tab.url)") {
                                coordinator.activeTabID = tab.id
                                coordinator.isCommandPalettePresented = false
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .frame(height: 240)

            HStack {
                Spacer()
                Button("Close") { coordinator.isCommandPalettePresented = false }
            }
        }
        .padding(16)
        .frame(width: 520)
        .task { await refreshPaletteResults(paletteQuery) }
    }

    private func refreshPaletteResults(_ q: String) async {
        if q.hasPrefix("* ") {
            let term = String(q.dropFirst(2)).lowercased()
            let all = await coordinator.bookmarks.allBookmarks()
            paletteBookmarks = term.isEmpty ? all : all.filter {
                $0.title.lowercased().contains(term) || $0.url.lowercased().contains(term) || $0.keyword.lowercased().contains(term)
            }
        } else if q.hasPrefix("^ ") {
            let term = String(q.dropFirst(2))
            paletteHistory = await coordinator.history.search(query: term, limit: 25)
        }
    }

    private var safetyPopoverContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Site Safety & Browser Controls")
                .font(.headline)

            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                GridRow {
                    Text("Blocked Pop-ups").font(.caption).foregroundStyle(.secondary)
                    Text("\(coordinator.safetySnapshot.blockedPopups)").font(.caption.monospaced())
                }
                GridRow {
                    Text("Blocked Downloads").font(.caption).foregroundStyle(.secondary)
                    Text("\(coordinator.safetySnapshot.blockedDownloads)").font(.caption.monospaced())
                }
                GridRow {
                    Text("Blocked Local Probes").font(.caption).foregroundStyle(.secondary)
                    Text("\(coordinator.safetySnapshot.blockedLANProbes)").font(.caption.monospaced())
                }
                GridRow {
                    Text("Shield Rules").font(.caption).foregroundStyle(.secondary)
                    Text("\(coordinator.uaManifest.ruleCount) active").font(.caption.monospaced())
                }
            }

            Divider()

            Picker("Search Engine", selection: Binding(
                get: { coordinator.searchEngine },
                set: { coordinator.searchEngine = $0 }
            )) {
                ForEach(SearchEngineKind.allCases, id: \.self) { eng in
                    Text(eng.displayName).tag(eng)
                }
            }
            .font(.caption)

            Picker("Browser Profile", selection: Binding(
                get: { coordinator.uaManifest.selectedMode },
                set: { mode in Task { await coordinator.setBrowserProfileMode(mode) } }
            )) {
                ForEach(BrowserProfileMode.allCases, id: \.self) { m in
                    Text(m.displayName).tag(m)
                }
            }
            .font(.caption)

            HStack {
                Button("Sync Shield Rules") {
                    Task { await coordinator.syncSecurityManifest() }
                }
                .controlSize(.small)
                Spacer()
                Button("Reset Tab") {
                    showSafetyPopover = false
                    Task { await coordinator.resetAndScrubActiveTab() }
                }
                .controlSize(.small)
                .tint(.red)
            }
        }
        .padding(14)
        .frame(width: 300)
    }

    private var streamsPopoverContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Detected Media Streams")
                .font(.headline)
            ForEach(coordinator.detectedStreams) { stream in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(stream.kind.badgeLabel)
                            .font(.caption2.monospaced())
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.cyan.opacity(0.2), in: Capsule())
                        Text(stream.title)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                    HStack {
                        Button("Play in Metal Player") {
                            let target = stream.variants.first?.streamURLString ?? stream.urlString
                            Task { await coordinator.playDetectedStream(target, title: stream.title) }
                            showStreamsPopover = false
                        }
                        .controlSize(.small)
                        Button("Export MP4…") {
                            let target = stream.variants.first?.streamURLString ?? stream.urlString
                            presentMP4SavePanel(streamURL: target, suggestedTitle: stream.title)
                        }
                        .controlSize(.small)
                    }
                }
                Divider()
            }
        }
        .padding(14)
        .frame(width: 320)
    }

    private var networkRouteSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Network Route Configuration")
                .font(.headline)

            Toggle("Enable Fail-Closed Proxy Route", isOn: $routeEnabled)

            Picker("Provider Preset", selection: $routeProvider) {
                ForEach(ProxyProviderKind.allCases, id: \.self) { p in
                    Text(p.displayName).tag(p)
                }
            }
            .onChange(of: routeProvider) { _, newVal in
                routeHost = newVal.defaultHost
                routePort = "\(newVal.defaultPort)"
            }

            HStack {
                TextField("Host", text: $routeHost)
                TextField("Port", text: $routePort)
                    .frame(width: 72)
            }

            Picker("Protocol", selection: $routeProtocol) {
                ForEach(ProxyProtocolKind.allCases, id: \.self) { proto in
                    Text(proto.displayName).tag(proto)
                }
            }

            TextField("Account Name (optional)", text: $routeUser)
            SecureField("Access Token (optional)", text: $routeToken)

            Text("Exit DNS Filter: \(routeProvider.dnsFilterName) · Timezone: \(routeProvider.exitTimezone)")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack {
                Button("Cancel") { showRouteSheet = false }
                Spacer()
                Button("Save Route") {
                    let parsedPort = UInt16(routePort) ?? routeProvider.defaultPort
                    let prof = ProxyProfile(
                        provider: routeProvider,
                        host: routeHost,
                        port: parsedPort,
                        proxyProtocol: routeProtocol,
                        isEnabled: routeEnabled
                    )
                    let auth = routeUser.isEmpty ? nil : ProxyAuthToken(username: routeUser, token: routeToken)
                    Task {
                        _ = await coordinator.applyProxyProfile(prof, auth: auth)
                        showRouteSheet = false
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    private func presentMP4SavePanel(streamURL: String, suggestedTitle: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = "\(suggestedTitle).mp4"
        if panel.runModal() == .OK, let dest = panel.url {
            Task {
                _ = await coordinator.exportDetectedStreamToMP4(streamURL: streamURL, destinationURL: dest)
            }
        }
    }

    @ViewBuilder
    private func renderTabPane(_ tab: BrowserTabModel?) -> some View {
        if let tab {
            if tab.url == "about:dashboard" {
                StartPageDashboardView(coordinator: coordinator)
            } else {
                OpaqueWebHostView(hostView: coordinator.surfaceHostView(for: tab.id))
            }
        } else {
            StartPageDashboardView(coordinator: coordinator)
        }
    }

    private var mainContentArea: some View {
        ZStack {
            if coordinator.isSplitViewActive, let secondary = coordinator.secondaryTab {
                HSplitView {
                    renderTabPane(coordinator.activeTab)
                        .frame(minWidth: 320)
                    renderTabPane(secondary)
                        .frame(minWidth: 320)
                }
            } else {
                renderTabPane(coordinator.activeTab)
            }

            if coordinator.media.hudState.isActive {
                MediaPlayerHUD(coordinator: coordinator.media)
            }
        }
    }
}
