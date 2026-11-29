# PrismWeb Architecture & Educational Engineering Guide

**Author:** Eric Ortiz (`https://github.com/eortiztech` · `https://www.linkedin.com/in/eortiztech/`)  
**Audience:** Systems engineers, Apple platform developers, and students learning how to build a native macOS browser, deterministic local search/indexing engine, and Metal-accelerated media pipeline from scratch without third-party dependencies.

---

## Standardized Study Tag Legend

| Tag | Meaning |
| :--- | :--- |
| `[ARCH-TAG: C17-ARENA]` | Caller-backed bump-arena memory management & lock-free C11 atomics |
| `[ARCH-TAG: URL-DEAMP-CNAME]` | Deterministic URL canonicalization, De-AMPing, SSRF firewall & DNS CNAME uncloaking |
| `[ARCH-TAG: FRECENCY-INDEX]` | Sub-millisecond local bookmark/history indexing, multi-tag filtering & domain purge |
| `[ARCH-TAG: HTML-TO-MD-FSM]` | Zero-allocation streaming HTML-to-Markdown finite-state serializer |
| `[ARCH-TAG: WEBKIT-ISOLATION]` | Sandboxed `WKWebView` encapsulation, zero `WKScriptMessageHandler`, `WKContentRuleList` & fail-closed proxy |
| `[ARCH-TAG: ZERO-COPY-METAL]` | Shared Apple Silicon uniform buffers, `CVPixelBuffer` → `MTLTexture` video & GPU overlays |

---

## Lesson 1 — Zero-Allocation C17 Arenas & Lock-Free Ring Buffers vs. ARC Heap Churn

`[ARCH-TAG: C17-ARENA]` `[LABEL: Sources/CoreC/core_engine.c · Sources/CoreC/devtools_engine.c · Sources/CoreC/media_engine.c]`

### Why Arenas Matter in a Browser Core
Modern browsers process thousands of URLs, HTTP headers, DOM tokens, and search queries per second. Allocating small heap objects per string via Swift ARC or `malloc`/`free` causes allocator contention, cache-line fragmentation, and unpredictable tail latency.

PrismWeb solves this by emplacing every hot-path C17 engine inside a single contiguous buffer owned by its Swift actor (`CoreArenaHandle` in `Sources/AppEngine/BrowserProtocols.swift`):

1. **Bump Allocation (`pw_arena_t`):** `pw_arena_alloc(arena, size_bytes, alignment)` aligns an integer offset with bitwise masking (`(offset + mask) & ~mask`) and advances a single pointer. Resetting an entire request scratchpad takes one store (`arena->offset = 0`).
2. **Fixed-Capacity Ring Buffers:** `core_devtools_tab_t` holds a **1,024-entry network ring** and a **512-entry console ring** in flat arrays. Recording an event overwrites the oldest slot modulo capacity in $O(1)$ time with zero reallocation and zero memory leaks under AddressSanitizer.
3. **Lock-Free Media Command Ring:** `core_media_ring_t` uses C11 `<stdatomic.h>` `memory_order_acquire` / `memory_order_release` head/tail indices so the Swift UI thread can push play/pause/seek/shader commands to a real-time media thread without mutexes.
4. **Deterministic Memory Scrubbing:** `core_secure_zero(ptr, len)` combines C11 Annex K `memset_s` with a `volatile uint8_t *` sweep so compilers cannot optimize away zeroization of Relay session keys, history records, or Highlight-to-Search query buffers.

> **[STUDY NOTE]:** Notice in `Sources/AppEngine/BrowserProtocols.swift` how `CoreArenaHandle` wraps the raw backing buffer in a `@unchecked Sendable` RAII class whose `deinit` calls `core_secure_zero` before `deallocate()`. This satisfies Swift 6.2 strict concurrency (`nonisolated deinit`) while guaranteeing deterministic cleanup across macOS 14+.

---

## Lesson 2 — Deterministic URL Sanitizer, De-AMP Canonicalizer, SSRF Firewall & CNAME Uncloaker

`[ARCH-TAG: URL-DEAMP-CNAME]` `[LABEL: Sources/CoreC/url_sanitizer.c · Sources/CoreC/hardening_engine.c · Sources/AppEngine/CnameShield.swift]`

Before WebKit opens a TCP socket or transmits HTTP headers, every candidate URL passes through a pure C17 deterministic pipeline:

1. **Tracking Parameter Stripping (`core_sanitize_url`):** Parses the query string in a single pass, removing known ad/social link decorators (`utm_*`, `fbclid`, `gclid`, `gbraid`, `wbraid`, `msclkid`, `ttclid`, `igshid`, `mc_eid`, `_hsenc`, `si`) while preserving functional parameters and fragments.
2. **De-AMP Canonicalization (`core_deamp_url`):** Unwraps `*.cdn.ampproject.org/c/s/...` and `google.*/amp/s/...` viewer shims, strips `?amp=1`, and trims trailing `/amp` suffixes back to the publisher's canonical origin.
3. **HTTPS-by-Default Upgrade (`core_upgrade_to_https`):** Upgrades `http://` to `https://` while automatically exempting loopback/LAN targets and per-session fallback allowlists.
4. **Obfuscated IPv4 / IPv6 / CGNAT / NAT64 SSRF Firewall (`pw_inspect_navigation_url_ex`):** Parses POSIX `inet_aton` shorthand (`127.1`), octal (`0177.0.0.1`), 32-bit decimal (`2130706433`), hex (`0x7f000001`), CGNAT (`100.64.0.0/10`), cloud metadata (`169.254.0.0/16`), IPv6 ULA (`fc00::/7`), link-local (`fe80::/10`), IPv4-mapped (`::ffff:127.0.0.1`), and NAT64 (`64:ff9b::/96`) literals in pure C17—preventing malicious webpages from port-scanning your homelab or local services.
5. **First-Party CNAME Tracker Uncloaking (`CnameShield.swift` + `core_cname_is_blocked`):** Resolves the canonical DNS target via `getaddrinfo(..., AI_CANONNAME)` inside a bounded 2,048-entry Swift actor LRU cache and binary-searches a sorted C17 table of known CNAME cloaking roots (e.g., `omtrdc.net`, `eulerian.net`, `pardot.com`, `2o7.net`).

> **[STUDY NOTE]:** Why put the binary search and URL parsers in C17 instead of Swift `URLComponents`? Because `URLComponents` allocates Foundation objects, normalizes edge cases inconsistently across OS versions, and cannot reject obfuscated octal/decimal IPv4 literals cleanly. Pure C17 gives byte-exact determinism across every macOS version and compiles cleanly with `-Wconversion -Werror`.

---

## Lesson 3 — Sub-Millisecond Local Bookmark/History Frecency Search & Streaming HTML-to-Markdown

`[ARCH-TAG: FRECENCY-INDEX]` `[ARCH-TAG: HTML-TO-MD-FSM]` `[LABEL: Sources/CoreC/bookmark_engine.c · Sources/CoreC/history_engine.c · Sources/CoreC/markdown_extractor.c]`

PrismWeb implements a 100% local, zero-cloud search and knowledge-retrieval engine:

### 1. Firefox-Style Bookmarks & Keyword Shortcuts (`bookmark_engine.c`)
- Stores up to fixed capacity inside a caller-backed arena with **O(1) case-insensitive keyword lookup** (`core_bookmark_lookup_keyword`) and **multi-tag intersection queries** (`core_bookmark_query_tags`).
- Supports Firefox-style address-bar query prefixes (`* ` to search bookmarks, `^ ` to search local history).

### 2. Local Frecency History & One-Click "Forget This Site" (`history_engine.c`)
- **Frecency Formula:** Combines recency decay buckets with visit frequency (`visit_count`) so frequently and recently visited pages float to the top of Command Palette (`Cmd+K`) results in `< 0.5 ms`.
- **Hard Operational Bypass:** `core_history_record_visit(..., is_relay_session, ...)` returns immediately without touching the arena whenever `is_relay_session == true`.
- **In-Place Domain Compaction (`core_history_purge_domain`):** Extracts the registrable domain (`core_extract_registrable_domain`, handling multi-part public suffixes like `.co.uk`), compacts matching records out of the flat table in place, and immediately scrubs trailing stale memory with `core_secure_zero`.

### 3. Streaming HTML-to-Markdown AI Extractor (`markdown_extractor.c`)
- `[ARCH-TAG: HTML-TO-MD-FSM]`: Implements a single-pass finite-state machine over raw UTF-8 HTML bytes—skipping `<script>`, `<style>`, and `<nav>` subtrees, decoding HTML entities, emitting structured headings/links/code blocks, prepending YAML ingestion frontmatter (`source`, `title`, `captured_at`), and estimating LLM token counts without building a DOM tree on the heap.

> **[STUDY NOTE]:** Notice how `core_history_purge_domain` pairs C17 arena compaction with `WKWebsiteDataStore.removeData` in Swift (`HistoryStore` + `WebCoordinator`) so one click (`search-cmd://history/forget-domain`) wipes both local history records and WebKit cookies/caches/IndexedDB atomically.

---

## Lesson 4 — Sandboxing `WKWebView`, Avoiding `WKScriptMessageHandler` & Fail-Closed Proxy Routing

`[ARCH-TAG: WEBKIT-ISOLATION]` `[LABEL: Sources/AppEngine/WebCoordinator.swift · Sources/AppEngine/ProxyTunnelMonitor.swift · Sources/AppEngine/SelfUpdatingSecurityEngine.swift]`

### Why `WKScriptMessageHandler` Is Strictly Forbidden
Registering a `WKScriptMessageHandler` exposes a persistent `window.webkit.messageHandlers.<name>.postMessage(...)` attack surface to untrusted page JavaScript (including compromised third-party scripts and XSS payloads). PrismWeb eliminates that entire class of bugs:

1. **Zero Persistent JS Bridges:** `Justfile` and `tools/verify_oracle.py` mechanically fail the build if `WKScriptMessageHandler` or `addScriptMessageHandler` appears anywhere in `Sources/`.
2. **One-Shot Read-Only Inspection:** DevTools, Computed Font inspection, and double-`requestAnimationFrame` preview paint flushes use bounded `WKWebView.callAsyncJavaScript(..., contentWorld: .page)` invocations triggered explicitly by native macOS events.
3. **Network-Layer `WKContentRuleList` (Zero `|` Disjunctions):** WebKit's C++ Content Blocker compiler rejects certain regex disjunctions (`|`) or compiles them inefficiently. PrismWeb's ruleset uses exact `if-domain` and `if-top-url` arrays to block ad/tracker domains, cryptominers, session-replay skimmers, third-party scripts on `/login` & `/checkout` pages, and `raw`/`ping` C2 exfiltration to raw IPs or non-standard ports—verified live via `WKContentRuleListStore.default().compileContentRuleList` inside `CoreCTests`.
4. **Operational Isolation (`isRelaySession == true`):**
   - Uses `WKWebsiteDataStore.nonPersistent()` and RAM-only PBKDF2-HMAC-SHA256 + AES-GCM `RelaySessionStore`.
   - Forces `webView.isInspectable = false`, blocks DevTools attachment, bypasses `HistoryStore`, and scrubs buffers on tab close or lock.
5. **Fail-Closed Proxy Routing (`ProxyTunnelMonitor.swift`):** Attaches macOS 14+ `Network.ProxyConfiguration` (`socksv5Proxy` / `httpCONNECTProxy`) directly to `WKWebsiteDataStore.proxyConfigurations` (zero root daemons or Network Extensions), verifies live RFC 1928 SOCKS5 handshakes via `NWConnection`, and cancels navigations if the configured route degrades.
6. **Zero-IPC Highlight-to-Search (`PrismHardenedWebView`):** Intercepts `willOpenMenu(_:with:)` in AppKit, strips leaking built-in WebKit `Search Web` / `Look Up` / `Translate` items, and prepends a C17-formatted `"Search [Engine] for \"…\" in New Tab"` item while skipping `<input type="password">` elements.

> **[STUDY NOTE]:** Combining C17 `pw_evaluate_threat_level` + `pw_detect_malicious_js_signature` with `WKNavigationDelegate`'s `preferences.allowsContentJavaScript = isContentJavaScriptEnabled` gives PrismWeb an instantaneous, browser-enforced JavaScript kill switch whenever a page triggers drive-by downloads, LAN probes, or obfuscated dropper signatures.

---

## Lesson 5 — Zero-Copy Hardware Video, Metal Shaders & Automatic FairPlay/EME DRM Fallback

`[ARCH-TAG: ZERO-COPY-METAL]` `[LABEL: Sources/ComputeMetal/include/shader_types.h · Sources/ComputeMetal/kernels.metal · Sources/ComputeMetal/VideoPresenter.swift · Sources/AppEngine/StreamCaptureEngine.swift]`

### Shared CPU/GPU Memory on Apple Silicon
Apple Silicon shares physical memory between CPU and GPU. PrismWeb exploits this with zero buffer copies:

1. **ABI-Locked Shared Headers (`shader_types.h` & `overlay_types.h`):** Every uniform struct (`pw_prism_backdrop_uniforms_t` = 64 bytes, `pw_media_video_uniforms_t` = 48 bytes, `pw_devtools_overlay_uniforms_t` = 112 bytes) is 16-byte aligned and protected by C17 `_Static_assert` and Metal `static_assert` checks so CPU/GPU layout drift fails at compile time.
2. **Zero-Copy Video Pipeline (`VideoPresenter.swift`):** `CVMetalTextureCacheCreateTextureFromImage` wraps hardware-decoded `CVPixelBuffer` frames (`hwdec=videotoolbox`) directly as `MTLTexture` objects, feeding `pw_media_video_compute_kernel` for optional real-time Anime4K detail enhancement and brightness/contrast/gamma/saturation grading.
3. **Unconditional DRM Fallback (`core_classify_media_target`):** Streaming targets containing FairPlay/EME DRM remain cleanly inside `WKWebView` with native VideoToolbox playback, while open HLS (`.m3u8`), DASH (`.mpd`), and direct streams can be sniffed by `StreamCaptureEngine`, parsed via C17 `pw_parse_hls_variant_line`, handed off to the Metal player, or muxed locally to `.mp4` via `AVAssetExportSession`.
4. **Non-Invasive DevTools Overlays (`DevToolsOverlayRenderer.swift`):** Renders Firefox Developer Edition–style Box-Model, CSS Grid tracks, and Flexbox overlays in a transparent, click-through `MTKView` (`hitTest` returns `nil`) without injecting a single synthetic `<div>` into the inspected page's DOM.

> **[STUDY NOTE]:** Run `just verify` to watch all five lessons validate end-to-end: Clang checks C17 strictness and Metal struct alignments, Metal compiles `kernels.metal` live on your GPU, Python verifies repository hygiene and zero-`|` content blocker rules, and Swift Testing executes all 9 vertical-slice tests both normally and under AddressSanitizer.
