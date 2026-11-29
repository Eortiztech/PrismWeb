# PrismWeb Coding Standards & Mechanical Invariants

## 1. Pure C17 Core (`Sources/CoreC/`)
- Compile strictly under `-std=c17 -Wall -Wextra -Werror -Wpedantic -Wconversion`.
- Zero `malloc`, `calloc`, `realloc`, `free`, `strdup`, `pthread_`, `mtx_`, `fopen`, `fclose`, `printf`, `fprintf`, `puts`, or Apple/ObjC imports.
- All hot lookup, query, ring-buffer, and serialization paths operate inside caller-provided `pw_arena_t` buffers or stack structs.
- Scrub sensitive buffers with `core_secure_zero` (volatile write barrier / `memset_s`).

## 2. ComputeMetal (`Sources/ComputeMetal/`)
- All C/MSL shared uniform structs MUST be 16-byte aligned with explicit `_Static_assert` / `static_assert` size and `offsetof` checks in `shader_types.h` and `overlay_types.h`.
- Use `MTLResourceStorageModeShared` for zero-copy Apple Silicon uniform updates and click-through transparent `MTKView` overlays.

## 3. Swift 6.2 Strict Concurrency (`Sources/AppEngine/`)
- Build cleanly with `-strict-concurrency=complete -warnings-as-errors`.
- Encapsulate all `WebKit` types inside `AppEngine`. Never register `WKScriptMessageHandler` / `addScriptMessageHandler`; use one-shot `WKWebView.callAsyncJavaScript` in `WKContentWorld.page`.
- Strictly enforce `webView.isInspectable = !isRelaySession` and zero disk persistence on `isRelaySession` tabs.
- All `WKContentRuleList` JSON rulesets MUST avoid `|` regex disjunctions.

## 4. Native macOS HIG & Strict Camouflage (`Sources/AppUI/`)
- Zero `WebKit`, `CoreC`, `ComputeMetal`, `Metal`, or `MetalKit` imports; zero HTML/CSS/JS chrome files.
- Zero banned words (`vault`, `password`, `secret`, `hidden`, `private`, `incognito`, `stealth`, `credential`) or lock/key/sunglasses emojis in user-facing string literals.
- Zero third-party packages (`Package.swift` `dependencies: []`).
