// SPDX-License-Identifier: MIT

import AppEngine
import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Five-tab dockable native macOS DevTools Drawer (`Opt+Cmd+I`).
public struct DevToolsDrawerView: View {
    let coordinator: WebCoordinator
    @State private var consoleInput: String = ""

    public init(coordinator: WebCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        let dt = coordinator.devTools
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    dt.isElementPickerActive.toggle()
                } label: {
                    Image(systemName: "viewfinder")
                }
                .buttonStyle(.plain)
                .help("Inspect Element (⇧⌘C)")

                Button {
                    dt.pickScreenColor()
                } label: {
                    Image(systemName: "eyedropper.halffull")
                }
                .buttonStyle(.plain)
                .help("Sample Screen Color (⌥⇧⌘P)")

                Button {
                    Task { await coordinator.refreshDevToolsSnapshots() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.plain)
                .help("Refresh DOM & Fonts")

                Divider().frame(height: 14)

                ForEach(DevToolsTabKind.allCases, id: \.self) { tab in
                    Button(tab.rawValue) {
                        dt.selectedTab = tab
                    }
                    .buttonStyle(.bordered)
                    .tint(dt.selectedTab == tab ? .accentColor : .secondary)
                    .controlSize(.small)
                }

                Spacer()

                Picker("Dock", selection: Binding(
                    get: { dt.dockMode },
                    set: { dt.dockMode = $0 }
                )) {
                    ForEach(DevToolsDockMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .labelsHidden()
                .frame(width: 130)
                .controlSize(.small)

                Button {
                    coordinator.toggleDevTools()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(nsColor: .controlBackgroundColor))

            Divider()

            switch dt.selectedTab {
            case .inspector:
                HSplitView {
                    List(dt.domPreviewLines.isEmpty ? ["Click Refresh to snapshot semantic DOM elements"] : dt.domPreviewLines, id: \.self) { line in
                        Text(line)
                            .font(.system(size: 11.5, design: .monospaced))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    InspectorSidebarView(coordinator: coordinator)
                        .frame(minWidth: 280)
                }
            case .console:
                VStack(spacing: 0) {
                    List(dt.consoleLines, id: \.self) { line in
                        Text(line)
                            .font(.system(size: 11.5, design: .monospaced))
                    }
                    Divider()
                    HStack {
                        TextField("Evaluate JS expression in WKContentWorld.page…", text: $consoleInput)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5, design: .monospaced))
                            .onSubmit {
                                let expr = consoleInput.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !expr.isEmpty else { return }
                                consoleInput = ""
                                Task { await coordinator.evaluateDevToolsConsole(expr) }
                            }
                        Button("Run") {
                            let expr = consoleInput.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !expr.isEmpty else { return }
                            consoleInput = ""
                            Task { await coordinator.evaluateDevToolsConsole(expr) }
                        }
                        .controlSize(.small)
                    }
                    .padding(8)
                }
            case .network:
                VStack(spacing: 10) {
                    Text("Network Waterfall Ring Buffer (\(dt.networkCount) requests)")
                        .font(.system(size: 11.5, design: .monospaced))
                    Button("Export HAR 1.2…") {
                        let har = dt.exportHAR(pageTitle: coordinator.activeTab?.title ?? "PrismWeb")
                        let panel = NSSavePanel()
                        panel.allowedContentTypes = [UTType(filenameExtension: "har") ?? .json]
                        panel.nameFieldStringValue = "prismweb-network.har"
                        if panel.runModal() == .OK, let dest = panel.url {
                            try? Data(har.utf8).write(to: dest, options: [.atomic])
                        }
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .storage:
                VStack(spacing: 10) {
                    Text("Site Cookies, localStorage, sessionStorage & IndexedDB")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Button("Clear Active Site Storage", role: .destructive) {
                        Task { await coordinator.execute(.forgetSite(nil)) }
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .security:
                VStack(alignment: .leading, spacing: 8) {
                    Text("Telemetry Shield Compiled: \(coordinator.isTelemetryShieldCompiled ? "Active" : "Pending")")
                    Text("Site Safety Level: \(coordinator.safetySnapshot.level.label)")
                    Text("Page Scripts: \(coordinator.isPageScriptsEnabled ? "Enabled" : "Disabled")")
                    Text("Network Route: \(coordinator.tunnelStatus.label)")
                    Text("Blocked Pop-ups: \(coordinator.safetySnapshot.blockedPopups) · Downloads: \(coordinator.safetySnapshot.blockedDownloads) · Local Probes: \(coordinator.safetySnapshot.blockedLANProbes)")
                }
                .font(.system(size: 11.5, design: .monospaced))
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }
}
