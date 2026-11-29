// SPDX-License-Identifier: MIT

import Foundation

public enum MediaRouteKind: Int, Codable, Sendable {
    case none              = 0
    case directNative      = 1
    case mseHandoff        = 2
    case webkitDrmFallback = 3
}

public enum MediaShaderPreset: String, CaseIterable, Codable, Sendable {
    case none     = "Off"
    case anime4K  = "Anime4K"
    case cubeLUT  = "3D LUT"
}

public enum MediaABLoopState: String, Codable, Sendable {
    case off   = "Off"
    case markA = "A Set"
    case active = "A-B Loop"
}

public struct MediaHUDState: Equatable, Sendable {
    public var isActive: Bool
    public var title: String
    public var streamURL: String
    public var route: MediaRouteKind
    public var isPaused: Bool
    public var isMuted: Bool
    public var isPiPActive: Bool
    public var playbackRate: Double
    public var shaderPreset: MediaShaderPreset
    public var abLoopState: MediaABLoopState
    public var subtitleTrackIndex: Int
    public var audioTrackIndex: Int
    public var chapterIndex: Int
    public var backendNote: String

    public init(
        isActive: Bool = false,
        title: String = "",
        streamURL: String = "",
        route: MediaRouteKind = .none,
        isPaused: Bool = false,
        isMuted: Bool = false,
        isPiPActive: Bool = false,
        playbackRate: Double = 1.0,
        shaderPreset: MediaShaderPreset = .none,
        abLoopState: MediaABLoopState = .off,
        subtitleTrackIndex: Int = 0,
        audioTrackIndex: Int = 0,
        chapterIndex: Int = 0,
        backendNote: String = "Metal VideoToolbox"
    ) {
        self.isActive = isActive
        self.title = title
        self.streamURL = streamURL
        self.route = route
        self.isPaused = isPaused
        self.isMuted = isMuted
        self.isPiPActive = isPiPActive
        self.playbackRate = playbackRate
        self.shaderPreset = shaderPreset
        self.abLoopState = abLoopState
        self.subtitleTrackIndex = subtitleTrackIndex
        self.audioTrackIndex = audioTrackIndex
        self.chapterIndex = chapterIndex
        self.backendNote = backendNote
    }
}

public protocol MediaCoordinating: AnyObject {
    @MainActor var hudState: MediaHUDState { get }
    @MainActor func classifyURL(_ rawURL: String, hasEMEDRM: Bool) -> MediaRouteKind
    @MainActor func handoff(url: String, title: String, hasEMEDRM: Bool) async -> MediaRouteKind
    @MainActor func togglePlayPause()
    @MainActor func closePlayer()
}
