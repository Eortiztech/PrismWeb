// SPDX-License-Identifier: MIT

import ComputeMetal
import CoreC
import Foundation

/// Coordinates `libmpv` + Metal zero-copy playback (`VideoPresenter`), optional `yt-dlp` MSE stream
/// resolution, lock-free C11 media transport commands, and unconditional `WKWebView` FairPlay/EME
/// DRM fallback (`ADR-0002`), degrading gracefully when optional Homebrew binaries are not installed.
@MainActor
@Observable
public final class MediaCoordinator: MediaCoordinating {
    public private(set) var hudState: MediaHUDState = .init()
    public let videoPresenter: VideoPresenter

    @ObservationIgnored private let ringHandle: CoreArenaHandle
    private var ringPtr: OpaquePointer { ringHandle.pointer }

    public nonisolated static var isLibmpvInstalled: Bool {
        let candidates = ["/opt/homebrew/lib/libmpv.dylib", "/usr/local/lib/libmpv.dylib"]
        return candidates.contains { FileManager.default.fileExists(atPath: $0) }
    }

    public nonisolated static var isYtDlpInstalled: Bool {
        let candidates = ["/opt/homebrew/bin/yt-dlp", "/usr/local/bin/yt-dlp"]
        return candidates.contains { FileManager.default.isExecutableFile(atPath: $0) }
    }

    public init(videoPresenter: VideoPresenter = VideoPresenter()) {
        self.videoPresenter = videoPresenter
        let sz = core_media_ring_size() + pw_arena_header_size() + 256
        self.ringHandle = CoreArenaHandle(byteCount: sz, emplace: { core_media_ring_create($0) })
    }

    public func classifyURL(_ rawURL: String, hasEMEDRM: Bool = false) -> MediaRouteKind {
        let bytes = Array(rawURL.utf8)
        let cRoute = bytes.withUnsafeBufferPointer { buf in
            core_classify_media_target(
                buf.baseAddress?.withMemoryRebound(to: CChar.self, capacity: buf.count) { $0 },
                buf.count,
                hasEMEDRM
            )
        }
        return MediaRouteKind(rawValue: Int(cRoute.rawValue)) ?? .none
    }

    public func handoff(url: String, title: String, hasEMEDRM: Bool = false) async -> MediaRouteKind {
        let route = classifyURL(url, hasEMEDRM: hasEMEDRM)
        guard route == .directNative || route == .mseHandoff else {
            return route
        }
        let backend: String
        if route == .mseHandoff && !Self.isYtDlpInstalled {
            backend = "Metal VideoToolbox (yt-dlp optional; using direct WebKit/AV fallback)"
        } else if Self.isLibmpvInstalled {
            backend = "libmpv + Metal VideoToolbox"
        } else {
            backend = "Metal VideoToolbox (native fallback)"
        }
        hudState = MediaHUDState(
            isActive: true,
            title: title.isEmpty ? url : title,
            streamURL: url,
            route: route,
            isPaused: false,
            isMuted: hudState.isMuted,
            isPiPActive: hudState.isPiPActive,
            playbackRate: 1.0,
            shaderPreset: hudState.shaderPreset,
            abLoopState: .off,
            subtitleTrackIndex: hudState.subtitleTrackIndex,
            audioTrackIndex: hudState.audioTrackIndex,
            chapterIndex: 0,
            backendNote: backend
        )
        return route
    }

    public func togglePlayPause() {
        hudState.isPaused.toggle()
        pushCommand(kind: CORE_MEDIA_CMD_PLAY_PAUSE, scalar: 0, intVal: hudState.isPaused ? 1 : 0)
    }

    public func stepFrame(forward: Bool) {
        hudState.isPaused = true
        pushCommand(kind: CORE_MEDIA_CMD_FRAME_STEP, scalar: 0, intVal: forward ? 1 : -1)
    }

    public func adjustRate(delta: Double) {
        setRate(hudState.playbackRate + delta)
    }

    public func setRate(_ rate: Double) {
        let clamped = min(4.0, max(0.25, (rate * 4.0).rounded() / 4.0))
        hudState.playbackRate = clamped
        pushCommand(kind: CORE_MEDIA_CMD_SET_SPEED, scalar: clamped, intVal: 0)
    }

    public func cycleABLoop() {
        switch hudState.abLoopState {
        case .off:    hudState.abLoopState = .markA
        case .markA:  hudState.abLoopState = .active
        case .active: hudState.abLoopState = .off
        }
        pushCommand(kind: CORE_MEDIA_CMD_SEEK_REL, scalar: 0, intVal: hudState.abLoopState == .active ? 2 : (hudState.abLoopState == .markA ? 1 : 0))
    }

    public func nextChapter() {
        hudState.chapterIndex += 1
        pushCommand(kind: CORE_MEDIA_CMD_SEEK_REL, scalar: 30.0, intVal: Int32(hudState.chapterIndex))
    }

    public func cycleSubtitles() {
        hudState.subtitleTrackIndex = (hudState.subtitleTrackIndex + 1) % 4
        pushCommand(kind: CORE_MEDIA_CMD_CYCLE_SUBTITLE, scalar: 0, intVal: Int32(hudState.subtitleTrackIndex))
    }

    public func cycleAudioTrack() {
        hudState.audioTrackIndex = (hudState.audioTrackIndex + 1) % 4
        pushCommand(kind: CORE_MEDIA_CMD_CYCLE_AUDIO, scalar: 0, intVal: Int32(hudState.audioTrackIndex))
    }

    public func toggleMute() {
        hudState.isMuted.toggle()
        pushCommand(kind: CORE_MEDIA_CMD_TOGGLE_MUTE, scalar: 0, intVal: hudState.isMuted ? 1 : 0)
    }

    public func togglePiP() {
        hudState.isPiPActive.toggle()
    }

    public func setShaderPreset(_ preset: MediaShaderPreset) {
        hudState.shaderPreset = preset
        let code: Int32 = preset == .anime4K ? 1 : (preset == .cubeLUT ? 2 : 0)
        pushCommand(kind: CORE_MEDIA_CMD_SET_SHADER, scalar: 0, intVal: code)
    }

    public func cycleShaderPreset() {
        let all = MediaShaderPreset.allCases
        let idx = all.firstIndex(of: hudState.shaderPreset) ?? 0
        setShaderPreset(all[(idx + 1) % all.count])
    }

    public func closePlayer() {
        hudState = .init()
    }

    private func pushCommand(kind: core_media_cmd_kind_t, scalar: Double, intVal: Int32) {
        var cmd = core_media_cmd_t(kind: kind, scalar_value: scalar, int_value: intVal)
        _ = core_media_ring_push(ringPtr, &cmd)
    }
}
