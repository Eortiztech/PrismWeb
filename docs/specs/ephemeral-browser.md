# Ephemeral Session Relay Specification
Defines camouflaged RAM-only `WKWebsiteDataStore.nonPersistent()` tabs (`isRelaySession == true`), PBKDF2-SHA256 + AES-GCM encrypted session state (`RelaySessionStore`), strict bypass of `HistoryEngine`/`FullTextIndex`/Wayback/`isInspectable`, and deterministic `core_secure_zero` scrubbing on close, minimize, or lock (`Cmd+L`).
