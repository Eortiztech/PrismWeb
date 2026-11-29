# AGENTS.md — PrismWeb Engineering Governance & Straightjacket

This repository enforces the **Zen Repository Architecture ("Straightjacket")** defined in [docs/adr/0001-zen-native-architecture.md](docs/adr/0001-zen-native-architecture.md) and [docs/adr/0002-native-libmpv-media-pipeline.md](docs/adr/0002-native-libmpv-media-pipeline.md).

## 1. Strict Layer DAG (`AppUI` → `AppEngine` → `CoreC` + `ComputeMetal`)

- **`Sources/CoreC/` (Pure ISO C17):** Deterministic arena-backed parsers, URL/AMP/CNAME sanitizers, bookmark & history frecency indexes, HTML-to-Markdown extractor, RSS/Atom/OPML feed parser, `libmpv` media router & lock-free ring buffer, and DevTools waterfall/HAR/WCAG/font engines.
  - MUST compile under `-std=c17 -Wall -Wextra -Werror -Wpedantic -Wconversion`.
  - MUST have ZERO `malloc`/`calloc`/`realloc`/`free`/`strdup`, ZERO locks (`pthread_`/`mtx_`), ZERO `stdio` I/O, and ZERO Apple/Objective-C imports.
  - Use C11 `<stdatomic.h>` counters and `core_secure_zero` for sensitive buffer scrubbing.
- **`Sources/ComputeMetal/` (Metal 4 / MSL):** Zero-copy `CVPixelBuffer` → `MTLTexture` video presentation (`hwdec=videotoolbox`), Anime4K & 3D `.cube` LUT shaders, DevTools Box-Model/Grid/Flexbox overlay pass, and Smoked-Obsidian optical prism backdrop shader via `MTLResourceStorageModeShared`.
- **`Sources/AppEngine/` (Swift 6.2 Strict Concurrency):** Encapsulates `WKWebView`, `WKWebsiteDataStore.nonPersistent()`, `WKContentRuleList`, PBKDF2 + AES-GCM `RelaySessionStore`, `yt-dlp` stream resolution + WebKit FairPlay/EME DRM fallback, `NSColorSampler` eyedropper, `search-cmd://` deep links, `PrismWeb.sdef` AppleScript bridge, and `http://127.0.0.1:9420/status` telemetry server.
- **`Sources/AppUI/` (Native macOS SwiftUI + AppKit HIG):** Pure native chrome only.
  - MUST NEVER import `WebKit`, `CoreC`, `ComputeMetal`, `Metal`, or `MetalKit`.
  - MUST contain ZERO `.html`, `.htm`, `.css`, `.js`, or `.ts` UI chrome files.
- **`tools/` (Build-Time Only):** Never bundled into `PrismWeb.app`. Standard-library Python 3 / Swift CoreGraphics scripts only.

## 2. Hard Prohibitions (Mechanically Enforced by `just verify`)

1. **`Package.swift` MUST declare `dependencies: []`** (zero third-party Swift/C packages; only Apple system frameworks + optional Homebrew `libmpv` per ADR-0002).
2. **Zero `WKScriptMessageHandler` / `addScriptMessageHandler`** anywhere in `Sources/`. All page inspection uses one-shot read-only `WKWebView.callAsyncJavaScript` in `WKContentWorld.page`.
3. **Strict Camouflage & Terminology Mandate (`Sources/AppUI/`):** Never include banned words (`vault`, `password`, `secret`, `hidden`, `private`, `incognito`, `stealth`, `credential`) or lock/key/sunglasses emojis (`🕶️`, `🔒`, `🔐`, `🗝️`) in user-facing UI strings, tooltips, or accessibility labels. Use neutral systems terminology (`Session Relay`, `Endpoint Dispatcher`, `Standby`, `Connected`, `Dispatch Input`, `Telemetry Shield`).
4. **Operational Isolation (`isRelaySession == true`):** Relay tabs MUST bypass `HistoryEngine` and `FullTextIndex`, force `webView.isInspectable = false`, suppress Wayback Machine `404` lookups, and zero all RAM buffers via `core_secure_zero` on close, minimize, or lock (`Cmd+L`).

## 3. Mandatory Verification Gate

Run `just verify` before completing any task:
- `arch-check` (DAG boundaries, zero third-party deps, zero script message bridges, UI camouflage scan, `Info.plist`/`entitlements`/`PrismWeb.sdef` lint)
- `c-check` (C17 strictness across all `CoreC` and `ComputeMetal` headers/sources)
- `metal-check` (live Metal shader compilation)
- `oracle-check` (`tools/verify_oracle.py` deterministic verification)
- `build`, `test`, and `test-asan` (Swift 6 strict concurrency + AddressSanitizer)
