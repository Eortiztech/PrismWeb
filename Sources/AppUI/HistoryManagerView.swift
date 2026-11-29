// SPDX-License-Identifier: MIT

import AppEngine
import SwiftUI

/// Strictly on-device History Manager (`Cmd+Y`) with click-to-open, Forget Site, and Purge controls.
public struct HistoryManagerView: View {
    let coordinator: WebCoordinator
    @State private var visits: [HistoryVisitItem] = []
    @State private var searchQuery: String = ""

    public init(coordinator: WebCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("Search local history…", text: $searchQuery)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: searchQuery) { _, next in
                        Task { @MainActor in visits = await coordinator.history.search(query: next) }
                    }
                Button("Purge All", role: .destructive) {
                    Task { @MainActor in
                        await coordinator.history.purgeAll()
                        visits = []
                    }
                }
            }
            .padding(10)

            Divider()

            List(visits) { item in
                HStack {
                    Button {
                        _ = coordinator.openTab(rawURL: item.cleanURL, isRelaySession: false)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title.isEmpty ? item.cleanURL : item.title)
                                .font(.callout.weight(.semibold))
                            Text(item.cleanURL)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Button("Forget Site", role: .destructive) {
                        Task { @MainActor in
                            await coordinator.forgetDomain(item.cleanURL)
                            visits = await coordinator.history.search(query: searchQuery)
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
        .task {
            visits = await coordinator.history.search(query: "")
        }
    }
}
