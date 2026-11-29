// SPDX-License-Identifier: MIT

import AppEngine
import SwiftUI

@main
public struct PrismWebApp: App {
    @State private var coordinator = WebCoordinator()

    public init() {}

    public var body: some Scene {
        WindowGroup("PrismWeb") {
            BrowserWindowView(coordinator: coordinator)
                .frame(minWidth: 960, minHeight: 620)
                .onAppear {
                    AutomationRegistry.shared.coordinator = coordinator
                    Task { @MainActor in
                        await coordinator.installTelemetryShieldIfNeeded()
                        await coordinator.startTelemetryServerIfNeeded()
                    }
                }
                .onOpenURL { url in
                    if let cmd = AutomationRouter.parseDeepLink(url) {
                        Task { @MainActor in await coordinator.execute(cmd) }
                    }
                }
        }
        .commands {
            PrismMenuCommands(coordinator: coordinator)
        }

        Window("Bookmarks Library", id: "bookmarks-library") {
            BookmarkLibraryView(coordinator: coordinator)
        }
        .defaultSize(width: 900, height: 580)

        Window("History Manager", id: "history-manager") {
            HistoryManagerView(coordinator: coordinator)
        }
        .defaultSize(width: 880, height: 560)
    }
}

private struct PrismMenuCommands: Commands {
    let coordinator: WebCoordinator
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Tab") {
                _ = coordinator.openTab(rawURL: "about:dashboard", isRelaySession: false)
            }
            .keyboardShortcut("t", modifiers: [.command])

            Button("Close Tab") {
                if let id = coordinator.activeTabID {
                    Task { @MainActor in await coordinator.closeTab(id) }
                }
            }
            .keyboardShortcut("w", modifiers: [.command])

            Button("Reopen Last Closed Tab") {
                _ = coordinator.reopenLastClosedTab()
            }
            .keyboardShortcut("t", modifiers: [.shift, .command])

            Divider()

            Button("New Session Relay Tab") {
                _ = coordinator.openTab(rawURL: "about:dashboard", isRelaySession: true)
            }
            .keyboardShortcut("n", modifiers: [.shift, .command])

            Button("Toggle Split View") {
                coordinator.isSplitViewActive.toggle()
            }
            .keyboardShortcut("n", modifiers: [.option, .command])

            Button("Command Palette") {
                coordinator.isCommandPalettePresented.toggle()
            }
            .keyboardShortcut("k", modifiers: [.command])

            Button("Reset Session Relay") {
                Task { @MainActor in await coordinator.lockAndScrubRelay() }
            }
            .keyboardShortcut("l", modifiers: [.command])

            Divider()

            Button("Export Page as AI Markdown…") {
                Task { @MainActor in _ = await coordinator.exportActivePageToMarkdown(presentSavePanel: true) }
            }
            .keyboardShortcut("e", modifiers: [.option, .command])

            Button("Media Handoff") {
                Task { @MainActor in await coordinator.execute(.mediaHandoff) }
            }
            .keyboardShortcut("v", modifiers: [.option, .command])

            Button("Toggle Picture-in-Picture") {
                coordinator.media.togglePiP()
            }
            .keyboardShortcut("p", modifiers: [.shift, .command])
        }

        CommandMenu("Spaces") {
            Button("Space 1") { coordinator.activeSpaceIndex = 1 }
                .keyboardShortcut("1", modifiers: [.control])
            Button("Space 2") { coordinator.activeSpaceIndex = 2 }
                .keyboardShortcut("2", modifiers: [.control])
            Button("Space 3") { coordinator.activeSpaceIndex = 3 }
                .keyboardShortcut("3", modifiers: [.control])
        }

        CommandMenu("Library") {
            Button("Bookmarks Library") {
                openWindow(id: "bookmarks-library")
            }
            .keyboardShortcut("o", modifiers: [.shift, .command])

            Button("History Manager") {
                openWindow(id: "history-manager")
            }
            .keyboardShortcut("y", modifiers: [.command])

            Divider()

            Button("Forget This Site") {
                Task { @MainActor in await coordinator.execute(.forgetSite(nil)) }
            }
            .keyboardShortcut(.delete, modifiers: [.option, .shift, .command])

            Button("Purge Local History") {
                Task { @MainActor in await coordinator.execute(.purgeHistory) }
            }
            .keyboardShortcut(.delete, modifiers: [.shift, .command])
        }

        CommandMenu("Develop") {
            Button("Toggle Web Inspector") {
                coordinator.toggleDevTools()
            }
            .keyboardShortcut("i", modifiers: [.option, .command])

            Button("Inspect Element") {
                Task { @MainActor in await coordinator.execute(.pickElement) }
            }
            .keyboardShortcut("c", modifiers: [.shift, .command])

            Button("Responsive Design Mode") {
                Task { @MainActor in await coordinator.execute(.toggleResponsive) }
            }
            .keyboardShortcut("m", modifiers: [.option, .command])

            Button("Color Eyedropper (WCAG & OKLCH)") {
                coordinator.devTools.pickScreenColor()
            }
            .keyboardShortcut("p", modifiers: [.option, .shift, .command])
        }
    }
}
