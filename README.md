<p align="center">
  <img src="docs/assets/prism_icon_preview.png" alt="PrismWeb Smoked-Obsidian Spectral Prism App Icon" width="168" />
</p>

<h1 align="center">PrismWeb</h1>

<p align="center">
  <strong>A Clean-Room Native macOS Browser, Local Search Engine &amp; Hardware Media Workbench</strong><br />
  Built from scratch in <strong>Pure ISO C17</strong>, <strong>Metal 4</strong>, and <strong>Swift 6.2 Strict Concurrency</strong> — with <strong>Zero Third-Party Dependencies</strong>.
</p>

[![CI](https://github.com/Eortiztech/PrismWeb/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/Eortiztech/PrismWeb/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

<p align="center">
  <img src="https://img.shields.io/badge/Swift-6.2_Strict_Concurrency-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6.2" />
  <img src="https://img.shields.io/badge/Core-Pure_ISO_C17-A8B9CC?style=flat-square&logo=c&logoColor=black" alt="ISO C17" />
  <img src="https://img.shields.io/badge/GPU-Metal_4_Zero--Copy-00F5FF?style=flat-square&logo=apple&logoColor=black" alt="Metal 4" />
  <img src="https://img.shields.io/badge/Platform-macOS_15%2B_(14.0%2B_SDK)-000000?style=flat-square&logo=apple&logoColor=white" alt="macOS 15+" />
  <img src="https://img.shields.io/badge/Dependencies-0_Third--Party-22C55E?style=flat-square" alt="Zero Dependencies" />
</p>

<p align="center">
  Authored by <strong>Eric Luis Ortiz</strong> ·
  <a href="https://github.com/Eortiztech">GitHub (@Eortiztech)</a> ·
  <a href="https://www.linkedin.com/in/eortiztech/">LinkedIn</a>
</p>

---

## Why PrismWeb Exists

> **New to PrismWeb?** Read [**Features, Security Architecture & Long-Term Vision (`docs/FEATURES_AND_VISION.md`)**](docs/FEATURES_AND_VISION.md) for the full mission statement, cybersecurity threat mapping, personal/enterprise/commercial MIT adoption guide, and complete subsystem feature matrix.

**PrismWeb** (`com.prismweb.browser`) is both a working native macOS browser and an **open-source educational reference** demonstrating how to architect a fast, privacy-hardened browser, local search/indexing engine, native developer tools suite, and hardware-accelerated media workbench without Chromium bloat, Electron wrappers, or external package trees.

Every layer enforces mechanical architectural invariants via `just verify` and `python3 tools/oss_audit_scrub.py`:

- **Pure C17 Real-Time Core (`Sources/CoreC/`):** Caller-backed bump arenas (`pw_arena_t`), zero heap allocations on hot paths, zero locks, zero `stdio`, C11 `<stdatomic.h>` counters, `core_secure_zero` (`memset_s` + volatile barrier), De-AMP & tracker URL sanitizer, obfuscated IPv4/IPv6/CGNAT/NAT64 SSRF firewall, CNAME tracker matcher, Firefox-style bookmark/tag/keyword index, local frecency history & one-click domain purge, streaming HTML-to-Markdown AI extractor, RSS/Atom parser, HLS `#EXT-X-STREAM-INF:` variant parser, and DevTools waterfall/HAR 1.2/WCAG 2.1 + OKLCH engine.
- **Metal 4 Zero-Copy GPU Layer (`Sources/ComputeMetal/`):** 16-byte `_Static_assert`-verified C/MSL uniform structs (`MTLResourceStorageModeShared`), Smoked-Obsidian Cyan-to-Magenta optical prism backdrop shader, Anime4K + color-grading compute pass (`CVPixelBuffer` → `MTLTexture`), and transparent click-through DevTools Box-Model/CSS Grid/Flexbox overlays.
- **Swift 6.2 Strict Concurrency Engine (`Sources/AppEngine/`):** Actor-isolated stores (`RelaySessionStore`, `HistoryStore`, `BookmarkStore`, `CnameShield`, `ProxyTunnelMonitor`, `SelfUpdatingSecurityEngine`, `StreamCaptureEngine`), encapsulated `PrismHardenedWebView` (`WKWebsiteDataStore.nonPersistent()`, zero `WKScriptMessageHandler`, WebKit `WKContentRuleList` with zero `|` regex disjunctions), fail-closed SOCKS5/HTTPS-CONNECT routing via macOS `Network.ProxyConfiguration`, anti-leak Highlight-to-Search context menus, offscreen double-RAF live preview capture, `search-cmd://` deep links, `PrismWeb.sdef` AppleScript automation, and loopback `http://127.0.0.1:9420/status`.
- **Native macOS SwiftUI + AppKit HIG Chrome (`Sources/AppUI/`):** Pure native UI with zero `WebKit`/`CoreC`/`Metal` imports, zero HTML/CSS/JS chrome files, strict neutral terminology, and Apple HIG **Smoked-Obsidian + Cyan-to-Magenta Spectral Prism** visual identity.

---

## System Architecture (Strict One-Way DAG)

```text
┌──────────────────────────────────────────────────────────────────────────────┐
│  Layer 3: Sources/AppUI/   (SwiftUI + AppKit HIG — Zero WebKit/CoreC/Metal)  │
│  BrowserWindowView · StartPageDashboard · Bookmarks · History · DevTools UI  │
└──────────────────────────────────────┬───────────────────────────────────────┘
                                       │ @Observable / Actors
                                       ▼
┌──────────────────────────────────────────────────────────────────────────────┐
│  Layer 2: Sources/AppEngine/  (Swift 6.2 Strict Concurrency — Zero IPC)      │
│  WebCoordinator · PrismHardenedWebView · RelaySessionStore · CnameShield     │
│  ProxyTunnelMonitor · StreamCaptureEngine · SelfUpdatingSecurityEngine       │
│  PreviewCaptureEngine · DevToolsCoordinator · AutomationRouter (9420/status) │
└──────────────────────────┬───────────────────────────┬───────────────────────┘
                           │ C17 ABI                   │ Shared MTLBuffer ABI
                           ▼                           ▼
┌───────────────────────────────────────┐ ┌────────────────────────────────────┐
│  Layer 1A: Sources/CoreC/ (ISO C17)   │ │  Layer 1B: Sources/ComputeMetal/   │
│  pw_arena_t · url_sanitizer · history │ │  shader_types.h (64B/48B 16B-aln)  │
│  bookmarks · markdown · feed · media  │ │  overlay_types.h (112B 16B-aln)    │
│  devtools (HAR/WCAG/OKLCH) · hardening│ │  kernels.metal · VideoPresenter    │
│  (ZERO malloc, locks, stdio, ObjC)    │ │  DevToolsOverlayRenderer (MTKView) │
└───────────────────────────────────────┘ └────────────────────────────────────┘
```

---

## End-User Installation (macOS Drag & Drop `.dmg`)

Don't want to compile from source? Download the prebuilt Apple Silicon installer directly:

1. Download **`PrismWeb-macOS-arm64.dmg`** from the [**Latest GitHub Release**](https://github.com/Eortiztech/PrismWeb/releases/latest).
2. Double-click **`PrismWeb-macOS-arm64.dmg`** to mount the installer volume in Finder.
3. **Drag and drop `PrismWeb.app` onto the `Applications` folder shortcut** inside the window.
4. Eject the disk image and launch **PrismWeb** from `/Applications` (or Spotlight).

> **First-Launch Note (macOS Gatekeeper):** `PrismWeb.app` is signed with an ad-hoc Hardened Runtime signature rather than a paid Apple Developer ID certificate. If macOS displays an unverified-developer prompt on first launch, either **Control-click `PrismWeb.app` in `/Applications` → click `Open`**, or clear the quarantine attribute once in Terminal:
> ```zsh
> xattr -cr /Applications/PrismWeb.app
> ```

---

## Developer Quick Start & Verification

Requires **macOS 14.0+** (macOS 15+ Apple Silicon recommended), **Xcode / Swift 6.0+**, **`just`**, and **Python 3** (build/audit only; never bundled into `PrismWeb.app`).

```zsh
# 1. Run all deterministic verification gates (Arch, C17, Metal, Oracle, Swift 6 build, Tests & ASan)
just verify

# 2. Run the open-source PII, secrets, clean-room provenance & 100% SPDX audit
python3 tools/oss_audit_scrub.py

# 3. Build release PrismWeb.app with procedural Smoked-Obsidian AppIcon.icns & ad-hoc Hardened Runtime
just bundle

# 4. Package the end-user drag-and-drop macOS Disk Image (build/PrismWeb-macOS-arm64.dmg)
just dmg

# 5. Export the Smoked-Obsidian + Cyan-to-Magenta 3-page Elgato Stream Deck icon pack
just export-deck
```

---

## How to Read This Codebase (Guided Learning Path)

New to building native browsers, zero-allocation C17 engines, or Metal-backed Swift 6 apps? Follow this curated 5-step reading path alongside our annotated [**Architecture & Engineering Study Guide**](docs/architecture-guide.md):

1. **Governance & Contracts First:** Read [AGENTS.md](AGENTS.md), [docs/adr/0001-zen-native-architecture.md](docs/adr/0001-zen-native-architecture.md), and [Package.swift](Package.swift) to see how compiler flags, layer boundaries, and `tools/verify_oracle.py` make architectural drift impossible.
2. **Lesson 1 — Zero-Allocation C17 Arenas & Ring Buffers:** Start at [Sources/CoreC/include/core_engine.h](Sources/CoreC/include/core_engine.h) and [Sources/CoreC/devtools_engine.c](Sources/CoreC/devtools_engine.c) to inspect bump allocation (`pw_arena_t`), C11 lock-free atomics, and fixed-capacity ring buffers.
3. **Lesson 2 — Deterministic URL/AMP/CNAME/SSRF Hardening:** Read [Sources/CoreC/url_sanitizer.c](Sources/CoreC/url_sanitizer.c), [Sources/CoreC/hardening_engine.c](Sources/CoreC/hardening_engine.c), and [Sources/AppEngine/CnameShield.swift](Sources/AppEngine/CnameShield.swift).
4. **Lesson 3 — Local Search, Frecency & Streaming HTML-to-Markdown:** Read [Sources/CoreC/bookmark_engine.c](Sources/CoreC/bookmark_engine.c), [Sources/CoreC/history_engine.c](Sources/CoreC/history_engine.c), and [Sources/CoreC/markdown_extractor.c](Sources/CoreC/markdown_extractor.c).
5. **Lesson 4 & 5 — WebKit Isolation & Zero-Copy Metal Presentation:** Read [Sources/AppEngine/WebCoordinator.swift](Sources/AppEngine/WebCoordinator.swift), [Sources/ComputeMetal/include/shader_types.h](Sources/ComputeMetal/include/shader_types.h), and [Sources/ComputeMetal/kernels.metal](Sources/ComputeMetal/kernels.metal).

---

## Documentation Index

| Document | Purpose |
| :--- | :--- |
| [docs/FEATURES_AND_VISION.md](docs/FEATURES_AND_VISION.md) | Mission statement, cybersecurity threat mapping, MIT personal/enterprise/commercial adoption guide & full feature matrix |
| [docs/architecture-guide.md](docs/architecture-guide.md) | 5-lesson educational walkthrough with `[ARCH-TAG]`, `[LABEL]`, and `[STUDY NOTE]` callouts |
| [docs/RELEASE_METRICS_AND_HISTORY.md](docs/RELEASE_METRICS_AND_HISTORY.md) | Measured codebase metrics, performance budgets, and `v0.1.0` → `v1.0.0` changelog |
| [docs/STREAMDECK_COMPANION_GUIDE.md](docs/STREAMDECK_COMPANION_GUIDE.md) | 3-page Elgato Stream Deck keymaps, `search-cmd://` deep links, `PrismWeb.sdef`, and `127.0.0.1:9420/status` |
| [docs/glossary.md](docs/glossary.md) | Canonical domain and systems terminology |
| [docs/coding-standards.md](docs/coding-standards.md) | Layer-by-layer mechanical compiler & security invariants |
| [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) | Clean-room boundaries for Apple SDKs, optional dynamic `libmpv`, and Lucide ISC icons |
| [SECURITY.md](SECURITY.md) | Security model and private vulnerability disclosure policy |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Clean-room PR checklist and CI verification gates |

---

## License

Released under the [MIT License](LICENSE) — Copyright (c) 2026 **Eric Ortiz**.
