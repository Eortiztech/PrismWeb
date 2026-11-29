# PrismWeb Glossary

Canonical domain and systems terminology for **PrismWeb** (`com.prismweb.browser`).

## Domain & Systems Terms

- **Arena (`pw_arena_t`)**: Caller-backed contiguous bump-allocator buffer in `Sources/CoreC/` executing parsing, URL sanitization, indexing, and serialization with zero dynamic heap allocations on hot paths.
- **Session Relay (`isRelaySession`)**: Camouflaged ephemeral browsing session backed by `WKWebsiteDataStore.nonPersistent()` and PBKDF2 + AES-GCM RAM storage (`RelaySessionStore`) that bypasses `HistoryEngine` and `FullTextIndex`, disables `webView.isInspectable`, suppresses Wayback `404` lookups, and zeroes RAM via `core_secure_zero` on close, minimize, or lock.
- **Telemetry Shield**: Pre-frame `WKContentRuleList` blocker (zero `|` regex disjunctions) + `CoreC` tracker/bounce/AMP/CNAME sanitizer + `Sec-GPC: 1` enforcement.
- **DeAmpRewriter**: Zero-allocation C17 canonicalizer (`core_deamp_url`) stripping Google AMP cache/viewer shims, AMP query flags, and trailing `/amp` segments.
- **HttpsUpgradePolicy**: Deterministic C17 scheme upgrader (`core_upgrade_to_https`) upgrading `http://` → `https://` except for loopback/LAN/local hosts or session-allowlisted fallback hosts.
- **CnameShield**: Actor-isolated DNS CNAME cloaking guard (`AI_CANONNAME`, bounded 2,048-entry LRU) backed by `core_cname_is_blocked` binary search.
- **BookmarkLibrary**: Firefox-style two-pane bookmark organizer (`Shift+Cmd+O`) backed by `bookmark_engine.c` inverted multi-tag & O(1) keyword index.
- **HistoryEngine**: Strictly local, zero-cloud browsing history engine (`Cmd+Y`) with frecency ranking, retention windows, excluded domains, and one-click **Forget This Site** (`core_extract_registrable_domain` + `core_history_purge_domain`).
- **NativeMediaEngine**: `libmpv` + Metal zero-copy `CVPixelBuffer` → `MTLTexture` (`hwdec=videotoolbox`) player with Anime4K / `.cube` 3D LUT shaders and automatic WebKit FairPlay/EME DRM fallback.
- **MarkdownExtractor**: Arena-backed streaming HTML-to-Markdown serializer (`markdown_extractor.c`) with YAML ingestion frontmatter and token budgeting.
- **FeedEngine**: Zero-allocation RSS 2.0, Atom, and OPML parser (`feed_engine.c`) powering the Start Page Dashboard feed cards.
- **DevToolsInspector**: 5-tab native macOS developer suite (`Opt+Cmd+I`), Metal Box-Model/Grid/Flex overlay (`Shift+Cmd+C`), Responsive Design Mode (`Opt+Cmd+M`), `NSColorSampler` WCAG 2.1/OKLCH eyedropper (`Opt+Shift+Cmd+P`), and Computed Font Inspector.
- **AutomationRouter**: Unified `search-cmd://` URL scheme dispatcher, `PrismWeb.sdef` AppleScript bridge, and loopback-only `http://127.0.0.1:9420/status` JSON telemetry server.
