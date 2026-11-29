# PrismWeb Engineering Metrics & Semantic Version History

**Author:** Eric Ortiz (`https://github.com/eortiztech` · `https://www.linkedin.com/in/eortiztech/`)  
**Bundle Identifier:** `com.prismweb.browser`  
**License:** MIT (Clean-Room Native macOS Implementation)

---

## 1. Quantitative Engineering & Performance Metrics

Every figure below is clearly labeled as either a **`[Measured Build Metric]`** (computed directly from the repository and verification pipeline) or a **`[Target Budget]`** (architectural design ceiling enforced by zero-allocation C17 and Metal engineering).

### Codebase Composition (`[Measured Build Metric]`)

| Architectural Layer | Language / Stack | Files | Lines of Code | Mechanical Verification Gate |
| :--- | :--- | :---: | :---: | :--- |
| `Sources/CoreC/` | Pure ISO C17 (`.c` / `.h`) | 18 | 3,552 | `clang -std=c17 -Wall -Wextra -Werror -Wpedantic -Wconversion` |
| `Sources/ComputeMetal/` | Metal 4 MSL + Swift + ABI `.h` | 5 | 518 | Live GPU `MTLDevice.makeLibrary` + `_Static_assert` ABI checks |
| `Sources/AppEngine/` | Swift 6.2 Strict Concurrency | 15 | 3,587 | `-strict-concurrency=complete -warnings-as-errors` |
| `Sources/AppUI/` | Native macOS SwiftUI / AppKit HIG | 8 | 1,047 | Zero `WebKit`/`CoreC`/`Metal` imports + UI camouflage gate |
| `Tests/CoreCTests/` | Swift Testing (`@Test`) | 1 | 450 | 9/9 suites passing + AddressSanitizer (`--sanitize address`) |
| `tools/` | Stdlib Python 3 & Swift CLI | 4 | 1,364 | Build-time only (never bundled in `PrismWeb.app`) |
| **Total Codebase** | **C17 + Metal + Swift 6.2 + Tools** | **51** | **10,518** | **`just verify` + `tools/oss_audit_scrub.py` (Exit `0`)** |

### Dependency, Latency, Memory & Security Benchmarks

| Category | Metric | Value | Classification | Notes |
| :--- | :--- | :--- | :---: | :--- |
| **Dependencies** | Third-party Swift / C packages | **0** | `[Measured Build Metric]` | `Package.swift` declares `dependencies: []` |
| **IPC Attack Surface** | `WKScriptMessageHandler` bridges | **0** | `[Measured Build Metric]` | Enforced statically by `Justfile` & `verify_oracle.py` |
| **SPDX / IP Hygiene** | MIT SPDX coverage in `Sources/` | **100% (46 / 46)** | `[Measured Build Metric]` | Enforced by `tools/oss_audit_scrub.py` |
| **Content Blocker** | Baseline `WKContentRuleList` rules | **10 rules (0 `\|` regex)** | `[Measured Build Metric]` | Ads, pop-unders, miners, skimmers, auth-page scripts, raw-IP C2, 3P cookies, notices |
| **Memory Footprint** | Cold-start / idle browser shell RAM | **< 38 MB** | `[Target Budget]` | Native SwiftUI/AppKit shell without Electron/Chromium process overhead |
| **CoreC Search Latency** | Arena frecency / URL / CNAME lookup | **< 0.5 ms** | `[Target Budget]` | Zero heap allocations on hot paths; stack & `pw_arena_t` buffers only |
| **Automation Latency** | Stream Deck `search-cmd://` IPC | **< 10 ms** | `[Target Budget]` | Direct macOS URL scheme dispatch + loopback `127.0.0.1:9420/status` |
| **Relay Isolation** | Ephemeral RAM-only Session Relay | **100% RAM-only** | `[Measured Build Metric]` | `nonPersistent()`, `isInspectable = false`, bypasses History, `core_secure_zero` scrub |
| **Hardening Coverage** | Anti-fingerprinting & network shields | **360° Multi-Layer** | `[Measured Build Metric]` | Obfuscated IPv4/IPv6/NAT64 firewall, CNAME uncloaker, De-AMP, WebRTC/viewport quantizer, fail-closed proxy |

---

## 2. Complete Semantic Version History (`v0.1.0` → `v1.0.0`)

### `v1.0.0` — Public MIT Open-Source Release, Apple HIG Prism Identity & Vellum Hardening Suite
- **Open-Source Release & IP Audit:** Added MIT `LICENSE` (`Copyright (c) 2026 Eric Ortiz`), 100% MIT SPDX headers across all 46 source files, `THIRD_PARTY_NOTICES.md`, `SECURITY.md`, `CONTRIBUTING.md`, hardened `.gitignore`, renamed `PrismWeb.sdef`, and built repeatable `tools/oss_audit_scrub.py`.
- **Apple HIG Smoked-Obsidian Spectral Prism Identity:** Unified `tools/generate_prism_icon.swift` (`824×824` continuous-curvature squircle in `#14161D → #06070A` with flint-glass prism and `#00F5FF → #3B82F6 → #8B5CF6 → #FF1E8A` spectral dispersion), `Sources/ComputeMetal/kernels.metal`, and `tools/export_streamdeck_profile.py` (`PrismWeb.streamDeckIconPack` + bundled `LICENSE-LUCIDE.txt`).
- **Vellum-Adapted Defense-in-Depth Modules (`hardening_engine.c` + 4 Swift 6 services):**
  1. Real-Time Site Safety Threat Monitor, malicious JS signature auto-kill switch, and one-click Reset & Scrub Tab.
  2. Native zero-daemon fail-closed SOCKS5 / HTTPS-CONNECT proxy routing (`ProxyTunnelMonitor`) with 5 provider presets, RFC 1928 handshake probes, and Keychain token storage.
  3. Zero-IPC HLS/DASH stream sniffer, C17 `#EXT-X-STREAM-INF:` master playlist variant parser, and local `AVAssetExportSession` MP4 muxer (`StreamCaptureEngine`).
  4. Anti-fingerprinting WebRTC/device-enumeration neutralization, `100×50 px` viewport quantizer, salted Safari/Chrome dynamic UA builder, and offline-first `SelfUpdatingSecurityEngine`.
  5. Zero-IPC Highlight-to-Search & anti-leak AppKit context menu (`PrismHardenedWebView`) stripping leaking system lookup items.
  6. Offscreen GPU-flushed double-RAF live website thumbnail capturer (`PreviewCaptureEngine`) powering Start Page Speed Dial previews.
- **Educational Documentation Suite:** Authored annotated `README.md`, 5-lesson `docs/architecture-guide.md`, `docs/RELEASE_METRICS_AND_HISTORY.md`, and `docs/STREAMDECK_COMPANION_GUIDE.md`.

### `v0.8.0` — Privacy Hardening Suite, Bookmarks, Start Page Dashboard & Native PrismDevTools
- **Brave-Grade Privacy & Resilience:** Implemented C17 `core_deamp_url`, `core_upgrade_to_https`, `core_cname_is_blocked` + actor-isolated `CnameShield`, Forgetful Mode on tab close, and HTTP `404`/`410`/`503` Wayback Machine dead-link detection.
- **Firefox-Style Bookmarks & Privacy History:** Added `bookmark_engine.c` (inverted multi-tag & O(1) keyword index), `history_engine.c` (frecency ranking + one-click **Forget This Site** domain compaction), and `BookmarkLibraryView` / `HistoryManagerView`.
- **Vivaldi-Style Start Page Dashboard:** Added `feed_engine.c` (RSS 2.0 / Atom parser) and `StartPageDashboardView` with customizable Speed Dial tiles.
- **Chrome & Firefox DevEd–Style `PrismDevTools`:** Built C17 1,024-net / 512-console ring buffers, HAR 1.2 & POSIX cURL exporters, WCAG 2.1 + OKLCH color analyzer (`NSColorSampler` eyedropper), Computed Font Inspector, Metal Box-Model/Grid/Flexbox overlay (`DevToolsOverlayRenderer`), and Responsive Design Mode.

### `v0.5.0` — Ephemeral Session Relay, AI Markdown Extractor & Native Metal Media Engine
- **Ephemeral Session Relay:** Built RAM-only PBKDF2-HMAC-SHA256 + AES-GCM `RelaySessionStore`, `WKWebsiteDataStore.nonPersistent()` isolation, `webView.isInspectable = false` guard, and `core_secure_zero` memory scrubbing on lock/close.
- **AI Markdown Extractor:** Implemented zero-allocation streaming HTML-to-Markdown FSM (`markdown_extractor.c`) with YAML frontmatter and token estimation.
- **Native Media Pipeline (`ADR-0002`):** Added `media_engine.c` (DRM classifier + C11 lock-free SPSC ring) and `VideoPresenter.swift` (`CVPixelBuffer` → `MTLTexture` Anime4K & color-grading compute pipeline with unconditional FairPlay/EME WebKit fallback).

### `v0.1.0` — Zen Repository Architecture ("Straightjacket") & Vertical Slice
- Established the strict 4-layer DAG (`AppUI` → `AppEngine` → `CoreC` + `ComputeMetal`), `Package.swift` zero-dependency mandate, `Justfile` + `tools/verify_oracle.py` mechanical gates, `pw_arena_t` C17 allocator, 16-byte aligned Metal ABI headers, and initial Swift 6.2 compiling vertical slice with AddressSanitizer CI.
