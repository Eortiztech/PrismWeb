#!/usr/bin/env python3
"""
PrismWeb Deterministic Verification Oracle (Standard Library Python 3 Only).
Verifies Zen Repository Architecture layout, pure C17 strictness, Metal ABI
static assertions, zero third-party deps, zero WKScriptMessageHandler bridges,
zero '|' ContentRuleList regex disjunctions, bundle ID, and UI camouflage.
"""

from __future__ import annotations

import json
import plistlib
import re
import subprocess
import sys
from pathlib import Path


REQUIRED_FILES = [
    ".gitignore", "AGENTS.md", "CONTRIBUTING.md", "Justfile", "LICENSE",
    "Package.swift", "README.md", "SECURITY.md", "THIRD_PARTY_NOTICES.md",
    "Info.plist", "PrismWeb.entitlements", "PrismWeb.sdef", "build.sh",
    "docs/glossary.md", "docs/coding-standards.md",
    "docs/architecture-guide.md", "docs/FEATURES_AND_VISION.md",
    "docs/LAUNCH_ANNOUNCEMENT.md", "docs/RELEASE_METRICS_AND_HISTORY.md",
    "docs/STREAMDECK_COMPANION_GUIDE.md",
    "docs/adr/0001-zen-native-architecture.md",
    "docs/adr/0002-native-libmpv-media-pipeline.md",
    "docs/specs/core-browser.md", "docs/specs/ephemeral-browser.md",
    "docs/specs/anti-js-shield.md", "docs/specs/federated-sso.md",
    "docs/specs/ai-markdown-export.md", "docs/specs/native-media-engine.md",
    "docs/specs/firefox-bookmarks.md", "docs/specs/privacy-history.md",
    "docs/specs/prism-hardening-suite.md", "docs/specs/start-page-dashboard.md",
    "docs/specs/native-devtools.md", "docs/specs/vellum-hardening-adaptations.md",
    "Sources/CoreC/include/core_engine.h", "Sources/CoreC/core_engine.c",
    "Sources/CoreC/include/url_sanitizer.h", "Sources/CoreC/url_sanitizer.c",
    "Sources/CoreC/include/bookmark_engine.h", "Sources/CoreC/bookmark_engine.c",
    "Sources/CoreC/include/history_engine.h", "Sources/CoreC/history_engine.c",
    "Sources/CoreC/include/markdown_extractor.h", "Sources/CoreC/markdown_extractor.c",
    "Sources/CoreC/include/feed_engine.h", "Sources/CoreC/feed_engine.c",
    "Sources/CoreC/include/media_engine.h", "Sources/CoreC/media_engine.c",
    "Sources/CoreC/include/devtools_engine.h", "Sources/CoreC/devtools_engine.c",
    "Sources/CoreC/include/hardening_engine.h", "Sources/CoreC/hardening_engine.c",
    "Sources/ComputeMetal/include/shader_types.h",
    "Sources/ComputeMetal/include/overlay_types.h",
    "Sources/ComputeMetal/kernels.metal",
    "Sources/ComputeMetal/VideoPresenter.swift",
    "Sources/ComputeMetal/DevToolsOverlayRenderer.swift",
    "Sources/AppEngine/BrowserProtocols.swift", "Sources/AppEngine/MediaProtocols.swift",
    "Sources/AppEngine/WebCoordinator.swift", "Sources/AppEngine/RelaySessionStore.swift",
    "Sources/AppEngine/MediaCoordinator.swift", "Sources/AppEngine/BookmarkStore.swift",
    "Sources/AppEngine/HistoryStore.swift", "Sources/AppEngine/CnameShield.swift",
    "Sources/AppEngine/DashboardLayoutStore.swift", "Sources/AppEngine/DevToolsCoordinator.swift",
    "Sources/AppEngine/AutomationRouter.swift",
    "Sources/AppEngine/ProxyTunnelMonitor.swift",
    "Sources/AppEngine/SelfUpdatingSecurityEngine.swift",
    "Sources/AppEngine/StreamCaptureEngine.swift",
    "Sources/AppEngine/PreviewCaptureEngine.swift",
    "Sources/AppUI/PrismWebApp.swift", "Sources/AppUI/BrowserWindowView.swift",
    "Sources/AppUI/StartPageDashboardView.swift", "Sources/AppUI/BookmarkLibraryView.swift",
    "Sources/AppUI/HistoryManagerView.swift", "Sources/AppUI/MediaPlayerHUD.swift",
    "Sources/AppUI/DevToolsDrawerView.swift", "Sources/AppUI/InspectorSidebarView.swift",
    "Tests/CoreCTests/CoreCTests.swift",
    "tools/verify_oracle.py", "tools/oss_audit_scrub.py",
    "tools/generate_prism_icon.swift", "tools/export_streamdeck_profile.py",
]


def main() -> int:
    root = Path(__file__).resolve().parent.parent
    failures = 0

    # 1. Exact directory tree presence
    missing = [rel for rel in REQUIRED_FILES if not (root / rel).is_file()]
    if missing:
        print(f"❌ Missing required repository files: {missing}", file=sys.stderr)
        failures += 1
    else:
        print(f"✓ Exact Zen repository layout verified ({len(REQUIRED_FILES)}/{len(REQUIRED_FILES)} files).")

    # 2. Bundle identifier check (`com.prismweb.browser`)
    with (root / "Info.plist").open("rb") as fh:
        plist = plistlib.load(fh)
    if plist.get("CFBundleIdentifier") != "com.prismweb.browser":
        print(f"❌ Expected CFBundleIdentifier com.prismweb.browser, got {plist.get('CFBundleIdentifier')}", file=sys.stderr)
        failures += 1

    # 3. Pure C17 compile check
    inc = root / "Sources" / "CoreC" / "include"
    for cf in sorted((root / "Sources" / "CoreC").glob("*.c")):
        res = subprocess.run(
            ["clang", "-std=c17", "-Wall", "-Wextra", "-Werror", "-Wpedantic", "-Wconversion", "-I", str(inc), "-fsyntax-only", str(cf)],
            capture_output=True, text=True,
        )
        if res.returncode != 0:
            print(f"❌ C17 check failed for {cf.name}:\n{res.stderr}", file=sys.stderr)
            failures += 1

    # 4. Metal ABI static assertions
    st = (root / "Sources" / "ComputeMetal" / "include" / "shader_types.h").read_text(encoding="utf-8")
    ov = (root / "Sources" / "ComputeMetal" / "include" / "overlay_types.h").read_text(encoding="utf-8")
    for tok in ["sizeof(pw_prism_backdrop_uniforms_t) == 64", "sizeof(pw_media_video_uniforms_t) == 48"]:
        if tok not in st:
            print(f"❌ Missing Metal ABI assertion: {tok}", file=sys.stderr)
            failures += 1
    if "sizeof(pw_devtools_overlay_uniforms_t) == 112" not in ov:
        print("❌ Missing DevTools Metal ABI assertion", file=sys.stderr)
        failures += 1

    # 5. Package.swift zero third-party deps
    if ".package(" in (root / "Package.swift").read_text(encoding="utf-8"):
        print("❌ Package.swift must declare dependencies: []", file=sys.stderr)
        failures += 1

    # 6. Zero WKScriptMessageHandler across Sources/
    bridge_re = re.compile(r"\b(WKScriptMessageHandler|addScriptMessageHandler)\b")
    for sf in (root / "Sources").rglob("*.swift"):
        if bridge_re.search(sf.read_text(encoding="utf-8")):
            print(f"❌ Forbidden script message bridge in {sf}", file=sys.stderr)
            failures += 1

    # 7. Telemetry Shield ContentRuleList JSON validity & zero '|' regex disjunctions
    wc = (root / "Sources" / "AppEngine" / "WebCoordinator.swift").read_text(encoding="utf-8")
    m = re.search(r'telemetryShieldRulesJSON = """\n(.*?)\n\s*"""', wc, re.S)
    if not m:
        print("❌ Missing telemetryShieldRulesJSON in WebCoordinator.swift", file=sys.stderr)
        failures += 1
    else:
        raw_json = m.group(1)
        if "|" in raw_json:
            print("❌ ContentRuleList JSON contains forbidden '|' disjunction", file=sys.stderr)
            failures += 1
        try:
            rules = json.loads(raw_json)
            if not isinstance(rules, list) or len(rules) < 3:
                print("❌ ContentRuleList JSON must contain at least 3 rules", file=sys.stderr)
                failures += 1
        except json.JSONDecodeError as exc:
            print(f"❌ Invalid ContentRuleList JSON: {exc}", file=sys.stderr)
            failures += 1

    # 8. Strict UI Camouflage compliance in Sources/AppUI/*.swift
    camo_re = re.compile(r"(vault|password|secret|hidden|private|incognito|stealth|credential|🕶️|🔒|🔐|🗝️)", re.I)
    for ui in sorted((root / "Sources" / "AppUI").glob("*.swift")):
        for lit in re.findall(r'"(?:\\.|[^"\\])*"', ui.read_text(encoding="utf-8")):
            hit = camo_re.search(lit)
            if hit:
                print(f"❌ UI camouflage violation in {ui.name}: {hit.group(0)} in {lit}", file=sys.stderr)
                failures += 1

    if failures > 0:
        print(f"❌ PrismWeb oracle failed with {failures} error(s).", file=sys.stderr)
        return 1
    print("✅ PrismWeb clean-room oracle verified cleanly.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
