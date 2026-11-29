// SPDX-License-Identifier: MIT

import AppEngine
import SwiftUI

/// Native macOS HUD overlay for `libmpv` + Metal zero-copy media playback.
public struct MediaPlayerHUD: View {
    let coordinator: MediaCoordinator

    public init(coordinator: MediaCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        VStack {
            Spacer()
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Button { coordinator.stepFrame(forward: false) } label: { Image(systemName: "backward.frame") }
                        .buttonStyle(.borderless)
                        .help("Step Back (,)")

                    Button { coordinator.togglePlayPause() } label: {
                        Image(systemName: coordinator.hudState.isPaused ? "play.fill" : "pause.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .help("Play / Pause (Space)")

                    Button { coordinator.stepFrame(forward: true) } label: { Image(systemName: "forward.frame") }
                        .buttonStyle(.borderless)
                        .help("Step Forward (.)")

                    VStack(alignment: .leading, spacing: 2) {
                        Text(coordinator.hudState.title)
                            .font(.callout.weight(.semibold))
                            .lineLimit(1)
                        Text(coordinator.hudState.backendNote)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    HStack(spacing: 4) {
                        Button("-") { coordinator.adjustRate(delta: -0.25) }.controlSize(.small)
                        Button(String(format: "%.2fx", coordinator.hudState.playbackRate)) { coordinator.setRate(1.0) }
                            .font(.caption.monospaced())
                            .controlSize(.small)
                        Button("+") { coordinator.adjustRate(delta: 0.25) }.controlSize(.small)
                    }

                    Button(coordinator.hudState.abLoopState.rawValue) { coordinator.cycleABLoop() }
                        .controlSize(.small)
                        .help("A-B Loop (⌥A)")

                    Button { coordinator.cycleSubtitles() } label: { Image(systemName: "captions.bubble") }
                        .buttonStyle(.borderless)
                        .help("Cycle Subtitles (S)")

                    Button { coordinator.cycleAudioTrack() } label: { Image(systemName: "waveform") }
                        .buttonStyle(.borderless)
                        .help("Cycle Audio Track (A)")

                    Button { coordinator.toggleMute() } label: {
                        Image(systemName: coordinator.hudState.isMuted ? "speaker.slash.fill" : "speaker.wave.2")
                    }
                    .buttonStyle(.borderless)
                    .help("Toggle Mute (M)")

                    Button { coordinator.togglePiP() } label: { Image(systemName: "pip") }
                        .buttonStyle(.borderless)
                        .help("Toggle Picture-in-Picture (⇧⌘P)")

                    Picker("Shader", selection: Binding(
                        get: { coordinator.hudState.shaderPreset },
                        set: { coordinator.setShaderPreset($0) }
                    )) {
                        ForEach(MediaShaderPreset.allCases, id: \.self) { preset in
                            Text(preset.rawValue).tag(preset)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 170)

                    Button { coordinator.closePlayer() } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain)
                }
            }
            .padding(12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(16)
        }
    }
}
