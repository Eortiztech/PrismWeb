// SPDX-License-Identifier: MIT

import AppEngine
import AppKit
import SwiftUI
import UniformTypeIdentifiers

private enum BookmarkSidebarSection: String, CaseIterable {
    case all = "All Bookmarks"
    case toolbar = "Bookmarks Toolbar"
    case imported = "Imported"
}

/// Firefox-style two-pane Bookmark Library (`Shift+Cmd+O`) backed by `BookmarkStore`.
public struct BookmarkLibraryView: View {
    let coordinator: WebCoordinator
    @State private var items: [BookmarkItem] = []
    @State private var selectedSection: BookmarkSidebarSection = .all
    @State private var filterText: String = ""
    @State private var newTitle: String = ""
    @State private var newURL: String = ""
    @State private var newKeyword: String = ""

    public init(coordinator: WebCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        NavigationSplitView {
            List(BookmarkSidebarSection.allCases, id: \.self, selection: $selectedSection) { section in
                Label(section.rawValue, systemImage: iconName(for: section))
                    .tag(section)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 180, ideal: 210)
        } detail: {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    TextField("Search bookmarks, tags, or keywords…", text: $filterText)
                        .textFieldStyle(.roundedBorder)
                    Button("Import…") {
                        presentImportPanel()
                    }
                    Button("Refresh") {
                        Task { @MainActor in items = await coordinator.bookmarks.allBookmarks() }
                    }
                }
                .padding(10)

                HStack(spacing: 6) {
                    TextField("Title", text: $newTitle)
                        .textFieldStyle(.roundedBorder)
                    TextField("https://…", text: $newURL)
                        .textFieldStyle(.roundedBorder)
                    TextField("Keyword", text: $newKeyword)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 90)
                    Button("Add") {
                        let url = newURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !url.isEmpty else { return }
                        let title = newTitle.isEmpty ? url : newTitle
                        Task { @MainActor in
                            _ = await coordinator.bookmarks.add(title: title, url: url, keyword: newKeyword)
                            items = await coordinator.bookmarks.allBookmarks()
                            newTitle = ""; newURL = ""; newKeyword = ""
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)

                Divider()
                List(filteredItems) { item in
                    Button {
                        _ = coordinator.openTab(rawURL: item.url, isRelaySession: false)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).font(.callout.weight(.semibold))
                                Text(item.url).font(.caption.monospaced()).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if !item.keyword.isEmpty {
                                Text(item.keyword)
                                    .font(.caption2.monospaced())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.15), in: Capsule())
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .task {
            items = await coordinator.bookmarks.allBookmarks()
        }
    }

    private func iconName(for section: BookmarkSidebarSection) -> String {
        switch section {
        case .all:      return "books.vertical"
        case .toolbar:  return "menubar.rectangle"
        case .imported: return "tray.and.arrow.down"
        }
    }

    private func presentImportPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, .html, .propertyList]
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            Task { @MainActor in
                _ = await coordinator.bookmarks.importBookmarks(from: url)
                items = await coordinator.bookmarks.allBookmarks()
            }
        }
    }

    private var filteredItems: [BookmarkItem] {
        let scoped: [BookmarkItem]
        switch selectedSection {
        case .all:      scoped = items
        case .toolbar:  scoped = items.filter { $0.folder == "Bookmarks Toolbar" }
        case .imported: scoped = items.filter { $0.tags.contains("imported") || $0.tags.contains("safari") }
        }
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return scoped }
        return scoped.filter {
            $0.title.lowercased().contains(q) || $0.url.lowercased().contains(q) || $0.keyword.lowercased().contains(q)
        }
    }
}
