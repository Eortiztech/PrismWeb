// SPDX-License-Identifier: MIT

import AppEngine
import SwiftUI

public enum InspectorPanelTab: String, CaseIterable, Sendable {
    case rules    = "Rules"
    case computed = "Computed"
    case boxModel = "Box Model"
    case fonts    = "Fonts"
}

/// Inspector right-hand sidebar housing the `NSColorSampler` WCAG 2.1 / OKLCH card
/// and segmented `Rules` | `Computed` | `Box Model` | `Fonts` views.
public struct InspectorSidebarView: View {
    let coordinator: WebCoordinator
    @State private var selectedPanel: InspectorPanelTab = .rules
    @State private var specimenText: String = "The quick brown fox jumps over the lazy dog"

    public init(coordinator: WebCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        let dt = coordinator.devTools
        VStack(spacing: 0) {
            if let sw = dt.activeSwatch {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(red: sw.fgR, green: sw.fgG, blue: sw.fgB))
                            .frame(width: 24, height: 24)
                        Text(sw.hex)
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                        Text(sw.wcagBadge)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.16), in: Capsule())
                        Spacer()
                    }
                    Text("\(sw.oklchCSS)  ·  \(sw.rgbCSS)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .padding(10)
                Divider()
            }

            Picker("Panel", selection: $selectedPanel) {
                ForEach(InspectorPanelTab.allCases, id: \.self) { tab in
                    if tab == .fonts {
                        Label(tab.rawValue, systemImage: "textformat.size").tag(tab)
                    } else {
                        Text(tab.rawValue).tag(tab)
                    }
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .padding(8)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    switch selectedPanel {
                    case .rules:
                        Text("Inline CSS Rule Editor")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    case .computed:
                        Text("Computed CSS Declarations")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    case .boxModel:
                        Text("Margin / Border / Padding / Content Geometry")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    case .fonts:
                        TextField("Specimen preview…", text: $specimenText)
                            .textFieldStyle(.roundedBorder)
                        Text(specimenText)
                            .font(.callout)
                        ForEach(dt.fontFaces) { face in
                            HStack {
                                Text(face.family).font(.callout.weight(.semibold))
                                Spacer()
                                Text("\(face.weightLabel) · \(face.formatLabel)")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding(10)
            }
        }
    }
}
