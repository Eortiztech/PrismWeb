# ADR-0002: Native libmpv + Metal Media Pipeline with WebKit DRM Fallback

## Status
Accepted

## Context
macOS WebKit natively supports FairPlay Streaming EME DRM for commercial streaming platforms, while power users also require frame-accurate playback, MKV/FLAC/HLS/DASH decoding, real-time Anime4K & `.cube` 3D LUT GPU shaders, and VideoToolbox hardware acceleration via `libmpv` and `yt-dlp`.

## Decision
1. Classify media targets deterministically in `Sources/CoreC/media_engine.c` (`core_classify_media_target`):
   - Direct containers/manifests (`.mkv`, `.mp4`, `.m3u8`, `.mpd`, `.flac`) → `directNative` (`libmpv` + `hwdec=videotoolbox` → zero-copy `CVPixelBuffer` → `MTLTexture`).
   - MSE video platforms (YouTube, Twitch, Vimeo) → `mseHandoff` (external `yt-dlp` resolution → `libmpv`).
   - DRM / EME origins (Netflix, Apple TV+, Disney+, Prime Video, or `has_eme == true`) → unconditional `webkitDrmFallback` in `WKWebView`.
2. Dynamic runtime linking to optional Homebrew `libmpv` keeps `Package.swift` strictly `dependencies: []` while maintaining zero-copy Metal shader post-processing.
