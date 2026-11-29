# PrismWeb: Features, Security Architecture & Long-Term Vision

**Author:** Eric Ortiz (`https://github.com/eortiztech` · `https://www.linkedin.com/in/eortiztech/`)  
**Bundle Identifier:** `com.prismweb.browser` · **License:** [MIT License](../LICENSE) · **External Dependencies:** `0` (`Package.swift` `dependencies: []`)

---

## 1. Mission Statement & Architectural Vision

### Restoring User Sovereignty & Deterministic Systems Engineering
Modern web browsers have evolved into multi-gigabyte, opaque monoliths bundled with hundreds of third-party dependencies, background telemetry daemons, and ad-tech conflicts of interest. Users and engineers are routinely forced to choose between convenience and transparency—trusting black-box binaries to mediate banking, source code, research, and daily communication.

**PrismWeb** was created to prove a different path is practical on Apple Silicon: a fast, auditable, clean-room native macOS browser and local search/indexing workbench that puts **user sovereignty**, **deterministic memory behavior**, and **zero-bloat craftsmanship** first. Every byte of parsing, URL sanitization, local search, GPU presentation, and session isolation lives inside ~10,500 lines of readable, mechanically verified source code.

### The "Prism" Design Philosophy
Just as an optical flint-glass prism splits a single mixed beam of light into distinct, clean spectral bands, **PrismWeb** strictly separates untrusted web execution from native Apple Silicon systems engineering through a compiler-enforced, one-way four-layer DAG:

```text
AppUI (SwiftUI + AppKit HIG)  ──▶  AppEngine (Swift 6.2 Strict Concurrency)  ──▶  CoreC (Pure ISO C17)
                                                                              └──▶ ComputeMetal (Metal 4 GPU)
```

- **Pure ISO C17 Real-Time Core (`Sources/CoreC/`):** All hot-path URL sanitizers, SSRF firewalls, bookmark/history frecency indexes, streaming HTML-to-Markdown extractors, RSS/Atom parsers, HLS variant parsers, and DevTools ring buffers run inside caller-backed bump arenas (`pw_arena_t`) and fixed-size stack structs—with **zero** `malloc`/`free`, **zero** mutex locks, **zero** `stdio`, and **zero** Apple/ObjC imports.
- **Zero-Copy Metal 4 GPU Layer (`Sources/ComputeMetal/`):** Shared Apple Silicon unified memory (`MTLResourceStorageModeShared`) with 16-byte `_Static_assert`-verified C/MSL ABI headers (`shader_types.h`, `overlay_types.h`) drives hardware video shaders (`CVPixelBuffer` → `MTLTexture`), transparent click-through DevTools Box-Model/Grid/Flexbox overlays, and the Smoked-Obsidian optical prism backdrop without CPU-GPU copies.
- **Swift 6.2 Strict Concurrency Boundary (`Sources/AppEngine/`):** Encapsulates `WKWebView` completely inside actor-isolated and `@MainActor` services built under `-strict-concurrency=complete -warnings-as-errors`, with **zero `WKScriptMessageHandler` bridges** anywhere in `Sources/` (all inspection uses bounded, one-shot, read-only `WKWebView.callAsyncJavaScript` in `WKContentWorld.page`).
- **Pure Native macOS HIG Chrome (`Sources/AppUI/`):** Built exclusively with native SwiftUI, AppKit, Apple SF Symbols, and semantic materials—importing neither `WebKit`, `CoreC`, nor `Metal`, and containing **zero** `.html`/`.css`/`.js` UI chrome files.

---

## 2. Why PrismWeb Matters in Today’s Cybersecurity Climate

Browser security is no longer just about rendering HTML safely; the browser is now the primary endpoint targeted by cross-site surveillance networks, first-party tracker cloaking, supply-chain script compromises, and session hijacking. PrismWeb maps each real-world threat directly to deterministic, auditable engineering controls:

### 1. Cross-Site Tracking & Social Profiling
- **The Threat:** Advertising networks and social platforms embed third-party pixels, link-decoration click IDs, third-party cookies, and browser fingerprinting probes (`RTCPeerConnection`, device enumeration, viewport metrics, and non-standard User-Agent strings) to correlate identity across unrelated websites.
- **PrismWeb’s Defense:**
  - **Network-Layer `WKContentRuleList` (`WebCoordinator.swift`):** Blocks third-party ad-servers, pop-unders, session-replay recorders, cryptominers, third-party cookies, and consent-banner clutter inside WebKit's C++ network layer with zero `|` regex disjunctions.
  - **Document-Start Fingerprint Hardening (`ManagedWebSurface` + `hardening_engine.c`):** Neutralizes `RTCPeerConnection`, `navigator.mediaDevices.enumerateDevices`, and `navigator.sendBeacon` at `.atDocumentStart`; quantizes non-fullscreen viewport reporting to `100×50 px` buckets (`pw_quantize_viewport`); sends `Sec-GPC: 1` and `DNT: 1`; and rotates per-host FNV-1a salted Safari/Chrome User-Agent profiles (`UAManifest`) with zero app-identifying tokens.
  - **Pre-Navigation Click-ID Stripping (`url_sanitizer.c`):** Strips `fbclid`, `gclid`, `gbraid`, `wbraid`, `ttclid`, `msclkid`, `igshid`, `mc_eid`, `_hsenc`, `si`, and `utm_*` parameters in pure C17 before WebKit sends HTTP headers.

### 2. Disguised First-Party Trackers, AMP Shims & Bounce Redirects
- **The Threat:** Trackers increasingly disguise third-party collection endpoints behind first-party DNS `CNAME` records (bypassing naïve domain blocklists), wrap publisher links inside Google AMP cache viewers, or route clicks through intermediate bounce-tracking shims.
- **PrismWeb’s Defense:**
  - **Async DNS CNAME Uncloaking (`CnameShield.swift` + `url_sanitizer.c`):** Resolves canonical DNS targets via `getaddrinfo(..., AI_CANONNAME)` inside an actor-isolated 2,048-entry LRU cache and binary-searches a deterministic C17 blocklist (`core_cname_is_blocked`) to catch cloaked analytics roots (`omtrdc.net`, `eulerian.net`, `pardot.com`, `2o7.net`).
  - **Deterministic De-AMPing & HTTPS-by-Default (`core_deamp_url`, `core_upgrade_to_https`):** Canonicalizes `*.cdn.ampproject.org` and `google.*/amp/` URLs directly to the publisher's origin and upgrades `http://` to `https://` while respecting local/LAN exemptions and session fallback allowlists.
  - **Obfuscated SSRF & Local-Network Firewall (`pw_inspect_navigation_url_ex`):** Rejects obfuscated IPv4 (`127.1`, octal `0177.0.0.1`, 32-bit decimal `2130706433`, hex `0x7f000001`), CGNAT (`100.64.0.0/10`), cloud metadata (`169.254.0.0/16`), IPv6 ULA/link-local, and NAT64 (`64:ff9b::/96`) probes in pure C17.

### 3. Compromised Third-Party Scripts & Form Skimmers
- **The Threat:** Magecart-style supply-chain attacks inject obfuscated JavaScript loaders or form skimmers into third-party scripts on login and checkout pages, exfiltrating tokens over raw IP literals or non-standard ports.
- **PrismWeb’s Defense:**
  - **Per-Tab JavaScript Kill Switch & Auto-Pause (`WebCoordinator.swift` + `hardening_engine.c`):** Enforces `WKWebpagePreferences.allowsContentJavaScript` at the WebKit policy layer via a one-click **JS: On / Off** control, and automatically pauses page scripts whenever C17 `pw_detect_malicious_js_signature` or `pw_evaluate_threat_level` detects cryptominers, obfuscated `eval(atob(...))` loaders, skimmers, drive-by downloads, or LAN probes.
  - **Auth-Page Script & Raw-IP C2 Exfiltration Rules (`telemetryShieldRulesJSON`):** Blocks third-party `script` loads on `/login`, `/signin`, `/auth`, `/oauth`, `/sso`, and `/checkout` top-level URLs (`if-top-url`), and blocks `raw`/`ping` (`XHR`/`fetch`/`beacon`) requests targeting raw IPv4/IPv6 literals or explicit non-standard TCP ports.
  - **Manual-Only Origin-Pinned Dispatch Input (`docs/specs/anti-js-shield.md`):** Never injects sensitive form inputs automatically on page load; dispatch requires explicit user invocation and strict HTTPS origin pinning, with zero `WKScriptMessageHandler` bridges.

### 4. Persistent Session & Endpoint Exposure
- **The Threat:** Shared workstations, compromised extensions, disk forensics, and accidental tunnel drops expose long-lived browser cookies, caches, local databases, and real client IP addresses.
- **PrismWeb’s Defense:**
  - **RAM-Only Session Relay Isolation (`RelaySessionStore.swift` + `WebCoordinator.swift`):** Relay tabs (`isRelaySession == true`) run exclusively on `WKWebsiteDataStore.nonPersistent()`, store encrypted session profiles via PBKDF2-HMAC-SHA256 + AES-GCM in RAM, bypass `HistoryStore`, disable `webView.isInspectable` and DevTools attachment, suppress dead-link archive queries, and zeroize memory with `core_secure_zero` (`memset_s` + volatile barrier) on close, reset, or lock.
  - **Fail-Closed Proxy Tunneling (`ProxyTunnelMonitor.swift`):** Attaches macOS 14+ `Network.ProxyConfiguration` (SOCKS5 / HTTPS CONNECT) directly to `WKWebsiteDataStore.proxyConfigurations` with Keychain token isolation (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`), periodic RFC 1928 SOCKS5 reachability probes via `NWConnection`, and automatic fail-closed navigation cancellation whenever a configured route drops.
  - **Forgetful Browsing & One-Click "Forget This Site" (`history_engine.c` + `HistoryStore.swift`):** Automatically purges site history and storage when the last tab for a Forgetful domain closes, or wipes a registrable domain on demand via `search-cmd://history/forget-domain` with in-place C17 arena compaction + `core_secure_zero`.

---

## 3. Adoption Guide: Personal, Enterprise & Commercial Use (MIT License)

PrismWeb is released under the permissive **[MIT License](../LICENSE)** with zero external dependencies and clean-room boundaries documented in [THIRD_PARTY_NOTICES.md](../THIRD_PARTY_NOTICES.md). You are encouraged to use, fork, sign, and extend it across personal, enterprise, commercial, and academic environments:

### Personal & Power-User Daily Driver
- **Distraction-Free Research & Reading:** Clean native macOS interface, instant fuzzy tab/command switching (`Cmd+K`), up to 4-pane Split View (`Opt+Cmd+N`), and Highlight-to-Search right-click menus (`PrismHardenedWebView`) that strip leaking system lookup items.
- **Vivaldi-Style Modular Start Page Dashboard:** Customizable Speed Dial tiles with live GPU-flushed offscreen PNG previews (`PreviewCaptureEngine`) and local zero-allocation RSS 2.0 / Atom feed cards (`feed_engine.c`).
- **Firefox-Style Bookmarks & Local History:** Two-pane multi-tag & O(1) keyword Bookmarks Library (`Shift+Cmd+O`, `bookmark_engine.c`) plus strictly local, zero-cloud frecency History (`Cmd+Y`, `history_engine.c`) with one-click **Forget This Site**.
- **Native Hardware Media Pipeline (`ADR-0002`):** Zero-copy `CVPixelBuffer` → `MTLTexture` presentation (`VideoPresenter.swift`), Anime4K & color-grading compute kernels, HLS/DASH stream sniffer & local MP4 muxer (`StreamCaptureEngine.swift`), optional Homebrew `libmpv` / `yt-dlp` handoff (`Opt+Cmd+V`), and automatic WebKit FairPlay/EME DRM fallback.
- **AI Context Extraction & Stream Deck Tactile Control:** Single-pass C17 HTML-to-Markdown serializer with YAML frontmatter and token budgeting (`Opt+Cmd+E`), paired with a 3-page Smoked-Obsidian Elgato Stream Deck companion pack (`just export-deck`).

### Enterprise & Security-Sensitive Deployments
Internal security, infrastructure, and IT engineering teams can fork PrismWeb, review every line of C17/Metal/Swift directly, and sign with their own Apple Developer ID certificate (`build.sh`)—with **zero per-seat browser licensing fees** and **zero Chromium fork maintenance**:
- **Hardened Administrative Consoles:** Lock down cloud, network, or SIEM admin portals using fail-closed SOCKS5/HTTPS-CONNECT proxy routing, C17 SSRF blocking, auth-page third-party script blocking, and instant script kill switches.
- **Proxy-Isolated Vendor & Analyst Portals:** Assign per-session non-persistent `Session Relay` profiles (`isRelaySession == true`) so contractor or threat-intelligence investigations leave zero local history, cookies, or WebKit inspector artifacts.
- **Zero-Telemetry Executive & Research Browsers:** Deploy a compiled native macOS `.app` backed by Apple's system WebKit security updates, audited mechanically by `just verify` and `python3 tools/oss_audit_scrub.py`.
- **Air-Gapped Internal Web-App Wrappers:** Customize `hardening_engine.c`'s host allowlists and `WKContentRuleList` rules to wrap internal tools inside a lightweight, sandboxed native shell.

### Commercial Products & Educational Forks
Startups, hardware builders, and educators are warmly invited to adapt individual layers under the MIT License:
- **Reuse `Sources/CoreC/`** as a standalone, zero-allocation C17 library for URL sanitization, De-AMPing, SSRF validation, frecency indexing, HLS manifest parsing, WCAG/OKLCH color math, or streaming HTML-to-Markdown conversion.
- **Reuse `Sources/ComputeMetal/`** for zero-copy `CVPixelBuffer` video shaders or transparent click-through `MTKView` GPU inspection overlays.
- **Reuse the Automation & Stream Deck IPC Layer (`search-cmd://`, `PrismWeb.sdef`, `http://127.0.0.1:9420/status`)** inside vertical macOS appliances, broadcast/media kiosks, or tactile studio controllers.
- **Teach Systems Programming:** Pair [docs/architecture-guide.md](architecture-guide.md) with `just verify` (`-Wall -Wextra -Werror -Wpedantic -Wconversion`, Swift 6 strict concurrency, and AddressSanitizer) as a hands-on curriculum for modern C17 + Metal + Swift 6 architecture.

---

## 4. Complete Feature Matrix & Keyboard / Hardware Reference

### CoreC Deterministic Engine (`Sources/CoreC/`)

| Capability | Shortcut / Trigger | Deep Link / ABI | Responsible Files |
| :--- | :--- | :--- | :--- |
| Bump Arena (`pw_arena_t`), `core_secure_zero`, C11 Atomics | Internal / Automatic | `pw_arena_alloc`, `core_secure_zero` | `Sources/CoreC/core_engine.c`, `include/core_engine.h` |
| Tracking Strip, De-AMP, HTTPS Upgrade, CNAME Binary Search | Pre-Navigation | `core_sanitize_url`, `core_deamp_url`, `core_upgrade_to_https`, `core_cname_is_blocked` | `Sources/CoreC/url_sanitizer.c`, `include/url_sanitizer.h` |
| Obfuscated IPv4/IPv6/NAT64 SSRF Firewall, Threat & JS Audit | Pre-Navigation / Live | `pw_inspect_navigation_url_ex`, `pw_evaluate_threat_level`, `pw_detect_malicious_js_signature` | `Sources/CoreC/hardening_engine.c`, `include/hardening_engine.h` |
| Streaming HTML-to-Markdown AI Extractor (YAML + Tokens) | `Opt+Cmd+E` | `search-cmd://page/export-ai-md` · `core_html_to_markdown` | `Sources/CoreC/markdown_extractor.c`, `include/markdown_extractor.h` |

### ComputeMetal GPU Layer (`Sources/ComputeMetal/`)

| Capability | Shortcut / Trigger | Deep Link / ABI | Responsible Files |
| :--- | :--- | :--- | :--- |
| Smoked-Obsidian Cyan-to-Magenta Optical Prism Backdrop | Start Page / Ambient | `pw_prism_backdrop_fragment` (64B 16B-aligned) | `Sources/ComputeMetal/kernels.metal`, `include/shader_types.h` |
| Zero-Copy `CVPixelBuffer` → `MTLTexture` + Anime4K / Grading | `Opt+Cmd+K` | `search-cmd://media/shader?preset=anime4k` · `pw_media_video_compute_kernel` | `Sources/ComputeMetal/VideoPresenter.swift`, `kernels.metal` |
| Click-Through Box-Model, CSS Grid & Flexbox GPU Overlay | `Shift+Cmd+C` | `search-cmd://devtools/pick-element` · `pw_devtools_overlay_fragment` (112B) | `Sources/ComputeMetal/DevToolsOverlayRenderer.swift`, `include/overlay_types.h` |

### Privacy, Site Safety & Hardening Shield

| Capability | Shortcut / Trigger | Deep Link (`search-cmd://`) | Responsible Files |
| :--- | :--- | :--- | :--- |
| Pre-Frame `WKContentRuleList` (Zero `\|` Disjunctions) | Always Active | Automatic on all `WKWebView` instances | `Sources/AppEngine/WebCoordinator.swift` |
| Per-Tab JavaScript Kill Switch & Auto-Pause on Risk | `Ctrl+Opt+Cmd+J` | `search-cmd://security/toggle-js` | `Sources/AppEngine/WebCoordinator.swift`, `Sources/AppUI/BrowserWindowView.swift` |
| One-Click Reset & Scrub Active Tab | Toolbar / Banner | `search-cmd://security/reset-tab` | `Sources/AppEngine/WebCoordinator.swift`, `Sources/AppEngine/AutomationRouter.swift` |
| First-Party DNS CNAME Uncloaking (2,048-Entry LRU) | Automatic | `CnameShield.inspectHost(_:)` | `Sources/AppEngine/CnameShield.swift`, `Sources/CoreC/url_sanitizer.c` |
| Fail-Closed SOCKS5 / HTTPS-CONNECT Proxy & Tunnel Monitor | Toolbar Route Pill | `ProxyTunnelMonitor` (5 provider presets + RFC 1928 probe) | `Sources/AppEngine/ProxyTunnelMonitor.swift`, `Sources/AppUI/BrowserWindowView.swift` |
| Self-Updating Dynamic Safari/Chrome UA & Shield Manifest | Safety Popover | `SelfUpdatingSecurityEngine` + `pw_quantize_viewport` | `Sources/AppEngine/SelfUpdatingSecurityEngine.swift`, `Sources/CoreC/hardening_engine.c` |
| Zero-IPC Highlight-to-Search & Anti-Leak Context Menu | Right-Click Selection | `PrismHardenedWebView` + `pw_build_search_url` | `Sources/AppEngine/WebCoordinator.swift`, `Sources/CoreC/hardening_engine.c` |
| HTTP `404`/`410`/`503` Dead-Link Detection | Automatic (Non-Relay) | `ManagedWebSurface.onDeadLinkDetected` | `Sources/AppEngine/WebCoordinator.swift` |

### Session Relay & Federated Sign-In

| Capability | Shortcut / Trigger | Deep Link (`search-cmd://`) | Responsible Files |
| :--- | :--- | :--- | :--- |
| Ephemeral Non-Persistent Session Relay Tab | `Opt+Shift+Cmd+N` | `search-cmd://relay/new-session` | `Sources/AppEngine/WebCoordinator.swift`, `Sources/AppEngine/RelaySessionStore.swift` |
| RAM-Only PBKDF2-HMAC-SHA256 + AES-GCM Profile Store | `Ctrl+Opt+Cmd+R` | `search-cmd://relay/toggle` | `Sources/AppEngine/RelaySessionStore.swift` |
| Instant Disconnect & `core_secure_zero` RAM Scrub | `Ctrl+Opt+Cmd+Backspace` | `search-cmd://relay/disconnect` | `Sources/AppEngine/RelaySessionStore.swift`, `Sources/AppEngine/WebCoordinator.swift` |
| RAM-Only Federated SSO Sign-In Flow | `Opt+Cmd+G` | `search-cmd://session/federated-signin` | `docs/specs/federated-sso.md`, `Sources/AppEngine/WebCoordinator.swift` |

### Bookmarks & Local Privacy History

| Capability | Shortcut / Trigger | Deep Link (`search-cmd://`) | Responsible Files |
| :--- | :--- | :--- | :--- |
| Firefox-Style Two-Pane Bookmarks Library (Multi-Tag / Keyword) | `Shift+Cmd+O` | `search-cmd://bookmark/library` | `Sources/CoreC/bookmark_engine.c`, `Sources/AppEngine/BookmarkStore.swift`, `Sources/AppUI/BookmarkLibraryView.swift` |
| Quick Bookmark Popover / Batch Open Tag | `Cmd+D` / `Opt+Cmd+B` | `search-cmd://bookmark/quick-add` · `search-cmd://bookmark/open-tag` | `Sources/AppEngine/BookmarkStore.swift` |
| Strictly Local Frecency History Manager (Relay-Bypassed) | `Cmd+Y` | `search-cmd://ui/history` | `Sources/CoreC/history_engine.c`, `Sources/AppEngine/HistoryStore.swift`, `Sources/AppUI/HistoryManagerView.swift` |
| One-Click "Forget This Site" & Forgetful Mode on Tab Close | `Opt+Shift+Cmd+Backspace` | `search-cmd://history/forget-domain` | `Sources/CoreC/history_engine.c`, `Sources/AppEngine/HistoryStore.swift`, `Sources/AppEngine/WebCoordinator.swift` |

### Start Page Dashboard & RSS Reader

| Capability | Shortcut / Trigger | Deep Link (`search-cmd://`) | Responsible Files |
| :--- | :--- | :--- | :--- |
| Modular Speed Dial Grid (`about:dashboard`) | `Cmd+T` / `Opt+Cmd+D` | `search-cmd://open?url=about:dashboard` | `Sources/AppEngine/DashboardLayoutStore.swift`, `Sources/AppUI/StartPageDashboardView.swift` |
| Zero-Allocation RSS 2.0 / Atom Feed Cards | Dashboard Load | `core_parse_feed_xml` | `Sources/CoreC/feed_engine.c`, `Sources/AppEngine/DashboardLayoutStore.swift` |
| Offscreen Double-RAF Live Website Thumbnail Capture | "Refresh Previews" | `PreviewCaptureEngine` (`> 4 KB` non-uniform PNG guard) | `Sources/AppEngine/PreviewCaptureEngine.swift`, `Sources/AppUI/StartPageDashboardView.swift` |

### Native Media Engine (`ADR-0002`)

| Capability | Shortcut / Trigger | Deep Link (`search-cmd://`) | Responsible Files |
| :--- | :--- | :--- | :--- |
| Media Handoff (`libmpv`/Metal + Unconditional FairPlay/EME Fallback) | `Opt+Cmd+V` | `search-cmd://media/handoff` | `Sources/CoreC/media_engine.c`, `Sources/AppEngine/MediaCoordinator.swift`, `Sources/AppUI/MediaPlayerHUD.swift` |
| Lock-Free C11 Media Command Ring (Play/Pause/Rate/Shaders) | `Space` / `[` / `]` / `Opt+Cmd+K` | `search-cmd://media/play-pause` · `search-cmd://media/shader` | `Sources/CoreC/media_engine.c`, `Sources/AppEngine/MediaCoordinator.swift` |
| Zero-IPC HLS/DASH Stream Sniffer, Variant Parser & Local MP4 Muxer | Toolbar Stream Badge | `StreamCaptureEngine` (`AVAssetExportSession` → `NSSavePanel`) | `Sources/AppEngine/StreamCaptureEngine.swift`, `Sources/CoreC/hardening_engine.c` |

### Native PrismDevTools & Inspector Sidebar

| Capability | Shortcut / Trigger | Deep Link (`search-cmd://`) | Responsible Files |
| :--- | :--- | :--- | :--- |
| 5-Tab Dockable Drawer (Inspector, Console, Network, Storage, Shield) | `Opt+Cmd+I` | `search-cmd://devtools/toggle` | `Sources/AppEngine/DevToolsCoordinator.swift`, `Sources/AppUI/DevToolsDrawerView.swift` |
| 1,024-Net / 512-Console C17 Ring Buffers, HAR 1.2 & cURL Export | DevTools Network Tab | `search-cmd://devtools/export-har` | `Sources/CoreC/devtools_engine.c`, `Sources/AppEngine/DevToolsCoordinator.swift` |
| Responsive Design Mode Presets (iPhone, iPad, Laptop, Desktop) | `Opt+Cmd+M` | `search-cmd://devtools/responsive` | `Sources/AppEngine/DevToolsCoordinator.swift`, `Sources/AppUI/DevToolsDrawerView.swift` |
| `NSColorSampler` Eyedropper with WCAG 2.1 Contrast & OKLCH | `Opt+Shift+Cmd+P` | `search-cmd://devtools/eyedropper` | `Sources/CoreC/devtools_engine.c`, `Sources/AppUI/InspectorSidebarView.swift` |
| Computed Font & WebFont Inspector | Inspector Sidebar | `core_devtools_normalize_font_face` | `Sources/CoreC/devtools_engine.c`, `Sources/AppUI/InspectorSidebarView.swift` |

### Elgato Stream Deck & Automation Surface

| Capability | Shortcut / Trigger | Endpoint / File | Responsible Files |
| :--- | :--- | :--- | :--- |
| 3-Page (45-Key) + Extended Smoked-Obsidian Icon Pack | `just export-deck` | `build/StreamDeck/PrismWeb.streamDeckIconPack` + `LICENSE-LUCIDE.txt` | `tools/export_streamdeck_profile.py`, `docs/STREAMDECK_COMPANION_GUIDE.md` |
| Instant Deep-Link Dispatch (`< 10 ms` Target Budget) | `search-cmd://...` | `AutomationRouter.parseDeepLink(_:)` | `Sources/AppEngine/AutomationRouter.swift`, `Info.plist` |
| Native macOS AppleScript Scripting Dictionary | `osascript` | `PrismWeb.sdef` (relay URL/title redaction enforced) | `PrismWeb.sdef`, `Sources/AppEngine/AutomationRouter.swift` |
| Loopback-Only JSON Status Telemetry | `GET /status` | `http://127.0.0.1:9420/status` | `Sources/AppEngine/AutomationRouter.swift` |
| Deterministic Smoked-Obsidian Procedural App Icon | `just bundle` | `build/AppIcon.icns` + `build/prism_icon_preview.png` | `tools/generate_prism_icon.swift`, `build.sh` |
