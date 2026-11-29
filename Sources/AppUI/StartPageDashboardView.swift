// SPDX-License-Identifier: MIT

import AppEngine
import AppKit
import SwiftUI

/// Vivaldi-style customizable Start Page Dashboard with live Preview Speed Dial tiles and RSS/Atom Feed Cards.
public struct StartPageDashboardView: View {
    let coordinator: WebCoordinator

    public init(coordinator: WebCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("PrismWeb")
                            .font(.largeTitle.weight(.bold))
                        Text("Smoked-Obsidian Optical Browser · Native macOS SwiftUI, C17 & Metal")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        Task { await coordinator.refreshSpeedDialPreviews() }
                    } label: {
                        Label(
                            coordinator.isRefreshingPreviews ? "Refreshing…" : "Refresh Previews",
                            systemImage: "photo.on.rectangle.angled"
                        )
                        .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .disabled(coordinator.isRefreshingPreviews)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 14)], spacing: 14) {
                    ForEach(coordinator.dashboard.speedDialTiles) { tile in
                        Button {
                            _ = coordinator.openTab(rawURL: tile.url, isRelaySession: false)
                        } label: {
                            VStack(spacing: 10) {
                                if let data = tile.previewPNGData, let img = NSImage(data: data) {
                                    Image(nsImage: img)
                                        .resizable()
                                        .aspectRatio(16.0 / 10.0, contentMode: .fill)
                                        .frame(height: 92)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                } else {
                                    Image(systemName: tile.symbolName)
                                        .font(.title2)
                                        .foregroundStyle(Color.cyan)
                                        .frame(height: 54)
                                }
                                Text(tile.title)
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(tile.url)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(14)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }

                if !coordinator.dashboard.feedItems.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Local Feed Reader")
                            .font(.headline)
                        ForEach(coordinator.dashboard.feedItems) { item in
                            Button {
                                _ = coordinator.openTab(rawURL: item.link, isRelaySession: false)
                            } label: {
                                HStack {
                                    Text(item.title)
                                        .font(.callout)
                                    Spacer()
                                    Image(systemName: "arrow.up.right")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(10)
                                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
