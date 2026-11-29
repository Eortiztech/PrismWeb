# Native Media Engine Specification
Defines `libmpv` + `hwdec=videotoolbox` zero-copy `CVPixelBuffer` → `MTLTexture` video presentation (`VideoPresenter.swift`), Anime4K & `.cube` 3D LUT Metal shaders, lock-free C17 SPSC command/event ring (`media_engine.c`), `yt-dlp` MSE handoff, and unconditional `WKWebView` FairPlay/EME DRM fallback.
