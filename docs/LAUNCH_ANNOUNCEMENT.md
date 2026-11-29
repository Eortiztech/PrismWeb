# PrismWeb v1.0.0 — Launch & Release Assets

**Author:** Eric Ortiz (`https://github.com/eortiztech/PrismWeb` · `https://www.linkedin.com/in/eortiztech/`)  
**Bundle Identifier:** `com.prismweb.browser` · **License:** MIT

---

## 1. Short Mission Statement (Hero Copy for README & GitHub About)

**GitHub Repository "About" Tagline:**
> Clean-room native macOS browser, local search engine, DevTools suite & Metal 4 media workbench built in Pure ISO C17, Metal 4, and Swift 6.2 Strict Concurrency — zero third-party dependencies, zero `WKScriptMessageHandler` bridges, MIT licensed.

**Hero Mission Statement:**

In today’s cybersecurity climate, the web browser is no longer a passive document viewer—it is the primary execution boundary separating your local system from behavioral profiling networks, CNAME-cloaked trackers, obfuscated script skimmers, and opaque telemetry pipelines. Yet most modern browsers ship as multi-gigabyte monoliths dependent on hundreds of external packages and sprawling runtime abstractions that make independent verification nearly impossible.

**PrismWeb** was engineered from a clean room to demonstrate a sharper alternative on Apple Silicon: a fast, auditable native macOS browser and local search/indexing workbench built exclusively in **Pure ISO C17 (`CoreC`)**, **Metal 4 (`ComputeMetal`)**, **Swift 6.2 Strict Concurrency (`AppEngine`)**, and **native SwiftUI / AppKit HIG (`AppUI`)**. With **zero third-party dependencies** (`Package.swift` `dependencies: []`), **zero `WKScriptMessageHandler` bridges**, and compiler-enforced architectural invariants verified under AddressSanitizer, PrismWeb separates untrusted web execution from deterministic local hardware—just as an optical prism separates raw light into clean spectral bands.

Released under the permissive **MIT License**, PrismWeb is built to be used, studied, forked, and extended. Whether you want a distraction-free daily driver, an educational systems-programming reference, a hardened enterprise console signed with your own Apple Developer ID, or a clean C17/Metal foundation for a commercial macOS appliance, the entire stack is yours to inspect and adapt.

---

## 2. LinkedIn Launch Post

Today I am open-sourcing **PrismWeb v1.0.0** — a clean-room native macOS browser, local search/indexing engine, DevTools suite, and Metal 4 media workbench built from scratch with **zero third-party dependencies**.

Why build a browser in 2026? Because in today's cybersecurity climate, we spend our entire digital lives inside multi-gigabyte browser monoliths that bundle opaque telemetry, sprawling dependency graphs, and sprawling JS-to-native bridges. I wanted to see what happens when you apply strict Apple Silicon systems engineering to the browser problem—and share the full blueprint openly as both a working tool and an educational reference.

**The 4-Layer Architecture ("Straightjacket"):**
- **`CoreC` (Pure ISO C17 · 3,552 LOC):** Zero `malloc`/`free` on hot paths, zero locks, zero `stdio`, compiled under `-std=c17 -Wall -Wextra -Werror -Wpedantic -Wconversion`. Powers caller-backed bump arenas, URL click-ID stripping, De-AMP canonicalization, obfuscated IPv4/IPv6/NAT64 SSRF blocking, CNAME tracker matching, frecency indexing, HLS variant parsing, and HAR 1.2 / WCAG 2.1 + OKLCH math.
- **`ComputeMetal` (Metal 4 · 518 LOC):** 16-byte `_Static_assert`-verified C/MSL shared uniform buffers (`MTLResourceStorageModeShared`) driving zero-copy `CVPixelBuffer` → `MTLTexture` Anime4K video kernels, transparent click-through DevTools Box-Model/Grid/Flex overlays, and the Smoked-Obsidian Cyan-to-Magenta prism backdrop.
- **`AppEngine` (Swift 6.2 Strict Concurrency · 3,587 LOC):** Actor-isolated stores with `-strict-concurrency=complete -warnings-as-errors` and **zero `WKScriptMessageHandler` bridges** anywhere in the codebase.
- **`AppUI` (Native macOS SwiftUI + AppKit HIG · 1,047 LOC):** Zero `WebKit`, `CoreC`, or `Metal` imports, zero HTML/CSS/JS chrome, and native Apple SF Symbols throughout.

**What ships in `v1.0.0`:**
- **Multi-Layer Telemetry & Hardening Shield:** Pre-frame `WKContentRuleList` (zero `|` regex disjunctions) blocking ads, pop-unders, cryptominers, session-replay recorders, auth-page 3rd-party scripts, and raw-IP/non-standard-port C2 calls, paired with async DNS CNAME uncloaking (`CnameShield`), De-AMPing, per-tab JS kill switch (`JS: On/Off`), and auto-pause on infected script signatures.
- **Ephemeral RAM-Only Session Relay & Fail-Closed Proxy Routing:** `WKWebsiteDataStore.nonPersistent()` tabs with PBKDF2-HMAC-SHA256 + AES-GCM RAM storage, `isInspectable = false` enforcement, macOS 14+ SOCKS5/HTTPS-CONNECT `ProxyConfiguration` with RFC 1928 reachability probes, and deterministic `core_secure_zero` memory scrubbing on close or lock.
- **Native Media Engine & Stream Capture:** Zero-copy Metal video presentation (`ADR-0002` optional dynamic Homebrew `libmpv` / `yt-dlp` handoff with unconditional FairPlay/EME WebKit fallback), plus a zero-IPC HLS/DASH stream sniffer, C17 `#EXT-X-STREAM-INF:` variant parser, and local `AVAssetExportSession` MP4 muxer.
- **Robot-Head AI Markdown Extractor (`Opt+Cmd+E`):** Single-pass C17 HTML-to-Markdown finite-state serializer emitting clean YAML frontmatter and token estimates directly for local LLM workflows.
- **Bookmarks, Local Frecency History & Vivaldi-Style Start Page:** Firefox-style multi-tag/keyword Bookmarks Library (`Shift+Cmd+O`), strictly local zero-cloud History (`Cmd+Y`) with one-click **Forget This Site**, RSS/Atom feed cards, and offscreen GPU-flushed live Speed Dial preview thumbnails.
- **Native `PrismDevTools` (`Opt+Cmd+I`):** 5-tab dockable inspector, 1,024-net / 512-console C17 ring buffers, HAR 1.2 & cURL export, Responsive Design Mode (`Opt+Cmd+M`), `NSColorSampler` WCAG 2.1 + OKLCH Eyedropper (`Opt+Shift+Cmd+P`), and Computed Font Inspector.
- **3-Page Elgato Stream Deck Pack (`just export-deck`):** 71 Smoked-Obsidian + Cyan-to-Magenta vector SVGs, double-clickable `PrismWeb.streamDeckIconPack`, `< 10 ms` `search-cmd://` deep links, `PrismWeb.sdef` AppleScript, and loopback `http://127.0.0.1:9420/status` telemetry.

PrismWeb is released under the **MIT License** — fork it, study the 5-lesson architecture guide, use it as a daily driver, or sign your own hardened enterprise console with your Apple Developer ID.

Explore the repository, architecture lessons, and release metrics here:
https://github.com/eortiztech/PrismWeb

#macOS #Swift6 #C17 #Metal #AppleSilicon #Cybersecurity #SystemsProgramming #OpenSource #BrowserEngineering #ElgatoStreamDeck

---

## 3. GitHub Release `v1.0.0` Notes (`CHANGELOG` / Release Body)

# PrismWeb v1.0.0 — Clean-Room Native macOS Release

**PrismWeb** (`com.prismweb.browser`) is a clean-room native macOS browser, local search/indexing engine, DevTools suite, and hardware-accelerated media workbench authored by **Eric Ortiz** (`https://github.com/eortiztech/PrismWeb`) and released under the **MIT License**.

### Highlights in `v1.0.0`

- **Pure Native 4-Layer Architecture (`AppUI` → `AppEngine` → `CoreC` + `ComputeMetal`):**
  - `10,518` total lines across `51` source and tooling files (`3,552` C17 · `518` Metal/ABI · `3,587` Swift 6.2 · `1,047` SwiftUI/AppKit · `450` Tests · `1,364` Build/Audit Tools).
  - **Zero third-party packages** (`Package.swift` `dependencies: []`) and **zero `WKScriptMessageHandler` bridges**.
- **Privacy, Site Safety & Hardening Suite:**
  - Pre-frame `WKContentRuleList` (`10` baseline rules, zero `|` regex disjunctions) blocking ad networks, pop-unders, cryptominers, session-replay scripts, third-party scripts on auth/checkout URLs, raw-IP/non-standard-port C2 exfiltration, third-party cookies, and consent clutter.
  - Pure C17 URL click-ID stripping, De-AMP canonicalization, HTTPS-by-Default upgrades, obfuscated IPv4/IPv6/CGNAT/NAT64 SSRF firewall, async DNS CNAME uncloaking (`CnameShield`), per-tab JavaScript kill switch (`JS: On/Off`) with automatic script pause on critical risk, and Highlight-to-Search anti-leak AppKit context menus (`PrismHardenedWebView`).
- **Ephemeral Session Relay & Fail-Closed Proxy Routing:**
  - Non-persistent RAM-only relay sessions backed by PBKDF2-HMAC-SHA256 + AES-GCM (`RelaySessionStore`), `isInspectable = false`, history bypass, and `core_secure_zero` scrubbing.
  - Zero-daemon macOS 14+ SOCKS5 / HTTPS-CONNECT proxy routing (`ProxyTunnelMonitor`) with 5 built-in provider presets, RFC 1928 reachability probes, Keychain token storage, and fail-closed navigation enforcement.
- **Local Productivity, Media & Developer Suite:**
  - Firefox-style multi-tag & keyword Bookmarks (`Shift+Cmd+O`), strictly local frecency History (`Cmd+Y`) with one-click **Forget This Site** & Forgetful Browsing, Vivaldi-style Start Page Dashboard with RSS/Atom feed cards and offscreen double-RAF live preview capture (`PreviewCaptureEngine`), and streaming C17 HTML-to-Markdown AI export (`Opt+Cmd+E`).
  - Zero-copy Metal video presentation (`VideoPresenter.swift`), HLS/DASH stream sniffer & local MP4 muxer (`StreamCaptureEngine.swift`), optional Homebrew `libmpv`/`yt-dlp` handoff (`ADR-0002`), and unconditional FairPlay/EME WebKit fallback.
  - 5-tab native `PrismDevTools` (`Opt+Cmd+I`), Metal Box-Model/Grid/Flexbox overlay (`Shift+Cmd+C`), Responsive Design Mode (`Opt+Cmd+M`), `NSColorSampler` WCAG 2.1 + OKLCH Eyedropper (`Opt+Shift+Cmd+P`), and Computed Font Inspector.
- **Apple HIG Smoked-Obsidian Prism Identity & Stream Deck Companion:**
  - 100% procedural CoreGraphics `AppIcon.icns` (`tools/generate_prism_icon.swift`) unified with `kernels.metal` and the 3-page (71-icon) `PrismWeb.streamDeckIconPack` (`search-cmd://`, `PrismWeb.sdef`, `http://127.0.0.1:9420/status`).

### Verified Build & Audit Telemetry (`v1.0.0`)

| Gate | Command | Status |
| :--- | :--- | :--- |
| **OSS Release & SPDX Audit** | `python3 tools/oss_audit_scrub.py` | **PASSED** — `0` PII leaks, `0` hardcoded user paths, `0` copyleft/unlicensed headers, `46/46` (`100%`) MIT SPDX coverage |
| **Architecture & Camouflage** | `just arch-check` | **PASSED** — DAG intact, `dependencies: []`, `0` `WKScriptMessageHandler`, `0` UI camouflage violations |
| **Pure C17 & Metal ABI** | `just c-check && just metal-check` | **PASSED** — `-std=c17 -Wall -Wextra -Werror -Wpedantic -Wconversion`, live GPU shader compile |
| **Repository Oracle** | `just oracle-check` | **PASSED** — All required layout, plist, ABI, and zero-`|` ruleset checks green |
| **Swift 6 Strict Build & Tests** | `just build && just test && just test-asan` | **PASSED** — `-strict-concurrency=complete -warnings-as-errors`, `9/9` tests green (standard + AddressSanitizer) |
| **Release App & Stream Deck** | `just bundle && just export-deck` | **PASSED** — Signed `build/PrismWeb.app` (`AppIcon.icns` + `PrismWeb.sdef`) & `71/71` SVGs + `LICENSE-LUCIDE.txt` |

### Quick Start (macOS 14.0+ / Apple Silicon Recommended)

```zsh
# Verify all architecture, C17, Metal, Swift 6, and AddressSanitizer gates
just verify

# Run the clean-room PII, license, and SPDX release audit
python3 tools/oss_audit_scrub.py

# Build and ad-hoc Hardened-Runtime sign build/PrismWeb.app
./build.sh release

# Export the 3-page Elgato Stream Deck icon pack & keymap
just export-deck
```

### Third-Party Notices Summary

PrismWeb ships with **zero vendored or static third-party code**. See [`THIRD_PARTY_NOTICES.md`](../THIRD_PARTY_NOTICES.md) for complete compliance details covering:
- **Apple macOS System SDKs:** Dynamic system framework linkage (`AppKit`, `SwiftUI`, `WebKit`, `Metal`, `AVFoundation`, `Network`, `Security`, `CryptoKit`).
- **Optional Runtime Media Tools (`libmpv` / `yt-dlp`):** Never vendored or statically linked; optional user-installed dynamic linkage / out-of-process invocation per `ADR-0002`.
- **Lucide Icons (ISC License):** Build-time only for the optional Stream Deck companion pack; full `LICENSE-LUCIDE.txt` is automatically bundled alongside and inside `PrismWeb.streamDeckIconPack`.
