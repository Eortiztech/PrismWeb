# ADR-0001: Zen Native Repository Architecture ("Straightjacket")

## Status
Accepted

## Context
Modern browsers frequently accumulate multi-process bloat, Electron/HTML UI layers, unchecked third-party dependency trees, and ad-hoc JavaScript injection bridges that expand attack surface and degrade startup latency.

## Decision
Enforce a strict, mechanically verified four-layer DAG:

`AppUI (SwiftUI/AppKit)` → `AppEngine (Swift 6.2 Actors + WebKit)` → `CoreC (Pure C17)` + `ComputeMetal (Metal 4)`

1. `Package.swift` declares `dependencies: []` (zero third-party Swift/C packages).
2. `Sources/CoreC/` is pure ISO C17 with zero heap allocations on hot paths and zero Apple framework imports.
3. `Sources/AppEngine/` strictly encapsulates `WKWebView`, `WKContentRuleList`, `WKWebsiteDataStore`, and automation surfaces with zero `WKScriptMessageHandler` bridges.
4. `Sources/AppUI/` uses pure native macOS SwiftUI + AppKit HIG with strict camouflage terminology enforcement.
5. `just verify` mechanically checks every boundary on every build.
