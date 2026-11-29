# Contributing to PrismWeb

Thank you for your interest in contributing to **PrismWeb**, an open-source native macOS browser and local search/indexing reference built by **Eric Ortiz** (`https://github.com/eortiztech`).

## Clean-Room Contribution Rules (Non-Negotiable)

All pull requests must obey the **Zen Repository Architecture ("Straightjacket")** documented in [AGENTS.md](AGENTS.md) and [docs/coding-standards.md](docs/coding-standards.md):

1. **Zero Third-Party Packages:** `Package.swift` must keep `dependencies: []`. Do not add SPM, CocoaPods, Carthage, npm, or vendored C/C++ packages.
2. **Strict Layer DAG:** `AppUI` → `AppEngine` → `CoreC` + `ComputeMetal`.
   - `Sources/CoreC/`: Pure ISO C17 (`-std=c17 -Wall -Wextra -Werror -Wpedantic -Wconversion`), zero heap allocations (`malloc`/`free`), zero locks, zero `stdio`, zero Apple/ObjC imports.
   - `Sources/ComputeMetal/`: 16-byte aligned C/MSL shared uniform structs with explicit `_Static_assert` checks.
   - `Sources/AppEngine/`: Swift 6.2 strict concurrency (`-strict-concurrency=complete -warnings-as-errors`), zero `WKScriptMessageHandler` / `addScriptMessageHandler`.
   - `Sources/AppUI/`: Pure native macOS SwiftUI + AppKit HIG, zero `WebKit`/`CoreC`/`ComputeMetal`/`Metal` imports, zero HTML/CSS/JS chrome files, strict UI camouflage terminology.
3. **SPDX & Clean-Room Provenance:**
   - Every source file in `Sources/` must carry `// SPDX-License-Identifier: MIT` (Swift/Metal) or `/* SPDX-License-Identifier: MIT */` (C17).
   - Never paste third-party or copyleft (`GPL`/`AGPL`/`LGPL`) source code into the repository.

## Mandatory Local Verification Before Opening a PR

Run all verification gates and ensure every command exits with code `0`:

```zsh
# 1. PII, secrets, clean-room provenance & SPDX audit
python3 tools/oss_audit_scrub.py

# 2. Architectural straightjacket, C17 strictness, Metal shaders, oracle, Swift 6 build, tests & ASan
just verify

# 3. Release .app bundle + deterministic AppIcon.icns generation
just bundle

# 4. Stream Deck companion pack export + Lucide ISC license check
just export-deck
```
