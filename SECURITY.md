# Security Policy — PrismWeb

## Supported Versions

| Version | Supported |
| :--- | :--- |
| `1.0.x` | Yes |
| `< 1.0.0` | No (pre-release milestones) |

## Architectural Security Boundaries

PrismWeb enforces defense-in-depth invariants verified mechanically on every build by `just verify` and `python3 tools/oss_audit_scrub.py`:

1. **Zero JS-to-Native IPC Bridges:** `WKScriptMessageHandler` and `addScriptMessageHandler` are strictly forbidden across `Sources/`. All page inspection uses bounded, one-shot, read-only `WKWebView.callAsyncJavaScript` in `WKContentWorld.page`.
2. **Pure C17 Zero-Allocation Parsers (`Sources/CoreC/`):** URL canonicalization, De-AMPing, obfuscated IPv4/IPv6/CGNAT/NAT64 SSRF blocking, CNAME tracker matching, HLS variant parsing, and history/DevTools ring buffers operate exclusively on fixed-size stack/arena buffers and are continuously verified under AddressSanitizer (`swift test --sanitize address`).
3. **Ephemeral Session Relay Isolation (`isRelaySession == true`):**
   - Backed strictly by `WKWebsiteDataStore.nonPersistent()` and RAM-only PBKDF2-HMAC-SHA256 + AES-GCM storage (`RelaySessionStore`).
   - Bypasses `HistoryStore`, disables `webView.isInspectable`, suppresses dead-link lookups, and scrubs transient buffers with `core_secure_zero` (`memset_s` + volatile barrier).
4. **Fail-Closed Proxy Routing:** When a SOCKS5 or HTTPS CONNECT proxy profile is enabled, navigations, manifest fetches, and live previews fail closed unless `ProxyTunnelMonitor` confirms active reachability.
5. **Loopback-Only Telemetry:** The local JSON status server binds strictly to `127.0.0.1:9420` and never exposes Session Relay URLs or titles.

## Reporting a Vulnerability

If you discover a security vulnerability in PrismWeb:

- **Do not** open a public GitHub issue containing exploit details.
- Report privately via GitHub Security Advisories at `https://github.com/eortiztech/prismweb/security/advisories/new`.
- Include reproduction steps, affected component (`CoreC`, `ComputeMetal`, `AppEngine`, `AppUI`, or `tools/`), and macOS / Swift toolchain versions.
- We aim to acknowledge reports within **48 hours** and provide a fix or mitigation plan promptly.
