# PrismWeb Specification: Vellum Hardening & Media Adaptations

This specification documents six native macOS hardening, routing, media-capture, and preview capabilities adapted cleanly from **Vellum** into **PrismWeb** under the Pure C17 (`Sources/CoreC/`) + Swift 6.2 Strict Concurrency (`Sources/AppEngine/`) + Native SwiftUI (`Sources/AppUI/`) straightjacket.

## 1. Real-Time Threat Monitor, Auto-JS Kill Switch & Reset Tab
- **C17 (`Sources/CoreC/hardening_engine.c`):** `pw_inspect_navigation_url_ex` (full POSIX obfuscated IPv4, IPv6 ULA/link-local/NAT64/IPv4-mapped, CGNAT, download-extension firewall), `pw_evaluate_threat_level` (`Safe` / `Caution` / `Critical`), `pw_is_punycode_or_suspicious_tld`, `pw_is_raw_ip_or_nonstandard_port_url`, `pw_detect_malicious_js_signature` (cryptominers, obfuscated loaders, skimmers, pop-unders), and `pw_should_auto_disable_js`.
- **Swift 6 (`WebCoordinator.swift`):** Expanded `WKContentRuleList` blocking 3rd-party scripts on auth/checkout URLs (`if-top-url`) and `raw`/`ping` C2 exfiltration to raw IPs or non-standard ports (zero `|` disjunctions), per-tab `JS: On/Off` kill switch in `decidePolicyFor navigationAction:preferences:`, automatic script pause on critical/infected-JS detections, and one-click `resetAndScrubActiveTab()`.

## 2. Native Fail-Closed Proxy Routing & Tunnel Monitor
- **C17 (`hardening_engine.c`):** Deterministic 5-provider SOCKS5/HTTPS-CONNECT preset table (`Mullvad`, `Proton VPN`, `NordVPN`, `Surfshark`, `Windscribe`), RFC 1123/IPv4 `pw_validate_endpoint`, and matched exit timezone lookup (`pw_timezone_for_proxy_provider`).
- **Swift 6 (`ProxyTunnelMonitor.swift`):** Zero-daemon macOS 14+ `Network.ProxyConfiguration` attached to `WKWebsiteDataStore.proxyConfigurations`, Keychain auth storage (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly` + `core_secure_zero`), `NWConnection` RFC 1928 SOCKS5/TCP reachability prober, periodic health monitor, and Fail-Closed navigation guard.

## 3. Zero-IPC HLS/DASH Stream Sniffer & Local MP4 Muxer
- **C17 (`hardening_engine.c`):** `pw_classify_stream_url` (with LAN/loopback/scheme/archive firewall), `#EXT-X-STREAM-INF:` master variant parser (`pw_parse_hls_variant_line`), and `pw_estimate_stream_size_mb`.
- **Swift 6 (`StreamCaptureEngine.swift`):** Actor-isolated HLS master playlist fetcher & variant sorter, duration prober, direct handoff to `MediaCoordinator` (Metal player), and local `AVAssetExportSession` MP4 export to a user-selected `NSSavePanel` destination.

## 4. Anti-Fingerprinting & Self-Updating Dynamic UA/Shield Engine
- **C17 (`hardening_engine.c`):** Zero-`stdio` auto-advancing Safari & Chrome UA generator (`pw_build_current_user_agent`) with zero app-identifying tokens, per-host FNV-1a salted mode selector (`pw_select_ua_mode_for_host`), and `100×50 px` viewport quantizer (`pw_quantize_viewport`, bypassed in fullscreen video).
- **Swift 6 (`SelfUpdatingSecurityEngine.swift` & `ManagedWebSurface`):** Offline-first atomic `Application Support/PrismWeb/shield_rules.json` & `ua_manifest.json` cache with fail-closed remote sync, plus document-start WebRTC/device-enumeration/`sendBeacon` neutralization.

## 5. Zero-IPC Highlight-to-Search & Anti-Leak Context Menu
- **C17 (`hardening_engine.c`):** RFC 3986 `pw_build_search_url`, custom `%s` template validator (`pw_validate_search_template`, `pw_format_custom_search_url`, `pw_extract_home_origin`), and UTF-8 safe `pw_format_truncated_preview`.
- **Swift 6 (`PrismHardenedWebView`):** Strips leaking WebKit `Search Web` / `Look Up` / `Translate` context menu items and injects `"Search [Engine] for \"…\" in New Tab"`, skipping password inputs and zeroizing query bytes via `core_secure_zero`.

## 6. Offscreen GPU-Flushed Live Website Preview Capturer
- **Swift 6 (`PreviewCaptureEngine.swift`):** Ephemeral offscreen `NSWindow` (`alphaValue = 0`, `ignoresMouseEvents = true`, `1280×800`) + `WKWebView` awaiting a double-`requestAnimationFrame` paint flush, validating PNGs against `< 4 KB` / transparent / solid-color blank frames, and tearing down all resources in `defer` to populate live Speed Dial thumbnails on `StartPageDashboardView`.
