#!/usr/bin/env python3
"""
PrismWeb Open-Source Release Audit & Scrubbing Gate (Standard Library Python 3 Only).

Scans the entire workspace (excluding .git/, build/, .build/, .swiftpm/) and exits
non-zero if any PII, hardcoded macOS user path, secret/token, local database snapshot,
legacy upstream reference, unlicensed/copyleft header, or missing SPDX header exists.

Usage:
    python3 tools/oss_audit_scrub.py            # Audit only (default CI gate)
    python3 tools/oss_audit_scrub.py --fix-spdx # Prepend missing MIT SPDX headers in Sources/
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

EXCLUDED_DIRS = {".git", "build", ".build", ".swiftpm", "__pycache__", "DerivedData"}
TEXT_SUFFIXES = {
    ".c", ".h", ".m", ".mm", ".metal", ".swift", ".py", ".sh", ".md",
    ".txt", ".json", ".plist", ".entitlements", ".sdef", ".yml", ".yaml",
    ".toml", ".gitignore", "",
}

FORBIDDEN_DATA_FILENAMES = {
    ".env",
    "bookmarks.json",
    "history.dat",
    "dashboard.json",
    "history.json",
    "cookies.sqlite",
}
FORBIDDEN_DATA_SUFFIXES = {".dat", ".sqlite", ".sqlite3", ".db", ".pem", ".key", ".p12"}

# Patterns constructed to avoid self-matching during audit
USER_PATH_RE = re.compile(r"/" + r"Users/[A-Za-z0-9._-]+/")
PRIVATE_KEY_RE = re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----")
TOKEN_RE = re.compile(r"\b(ghp_[A-Za-z0-9]{20,}|gho_[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{16}|xox[baprs]-[A-Za-z0-9-]{10,}|sk-[A-Za-z0-9]{24,})\b")
EMAIL_RE = re.compile(r"\b[A-Za-z0-9._%+-]+@(?!example\.(?:com|org|net)\b)(?![23]x\.(?:png|svg|jpg)\b)[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b")
PHONE_RE = re.compile(r"(?<!\d)(?:\+?1[-.\s]?)?\(?\d{3}\)?[-.\s]\d{3}[-.\s]\d{4}(?!\d)")

LEGACY_PATTERNS = [
    re.compile(r"driceroland" + r"/Search", re.I),
    re.compile(r"searchbrowser" + r"\.app", re.I),
    re.compile(r"\bSearch" + r"\.sdef\b"),
]

COPYLEFT_RE = re.compile(r"\b(GNU General Public License|GNU Lesser General Public License|GNU Affero|GPLv[23]|AGPL|LGPL)\b", re.I)
COPYRIGHT_RE = re.compile(r"Copyright\s*\(c\)\s*([^\n]+)", re.I)


def iter_repo_files(root: Path) -> list[Path]:
    files: list[Path] = []
    for path in sorted(root.rglob("*")):
        rel_parts = path.relative_to(root).parts
        if any(part in EXCLUDED_DIRS for part in rel_parts):
            continue
        if path.is_file():
            files.append(path)
    return files


def spdx_header_for(path: Path) -> str | None:
    if path.suffix in {".c", ".h"}:
        return "/* SPDX-License-Identifier: MIT */"
    if path.suffix in {".swift", ".metal"}:
        return "// SPDX-License-Identifier: MIT"
    return None


def apply_spdx_headers(root: Path) -> int:
    updated = 0
    for path in sorted((root / "Sources").rglob("*")):
        if not path.is_file():
            continue
        header = spdx_header_for(path)
        if header is None:
            continue
        text = path.read_text(encoding="utf-8")
        if "SPDX-License-Identifier: MIT" in text.splitlines()[:5]:
            continue
        path.write_text(f"{header}\n\n{text}", encoding="utf-8")
        updated += 1
    return updated


def run_audit(root: Path) -> int:
    findings: list[str] = []
    self_path = Path(__file__).resolve()

    # 1. Required OSS release & compliance files
    required_oss = [
        "LICENSE",
        "THIRD_PARTY_NOTICES.md",
        "SECURITY.md",
        "CONTRIBUTING.md",
        ".gitignore",
        "PrismWeb.sdef",
        "Package.swift",
    ]
    for rel in required_oss:
        if not (root / rel).is_file():
            findings.append(f"[MISSING] Required OSS file not found: {rel}")

    if (root / ("Search" + ".sdef")).exists():
        findings.append("[LEGACY] Old scripting definition file still present; must be renamed to PrismWeb.sdef")

    # 2. Verify MIT LICENSE attribution
    lic_path = root / "LICENSE"
    if lic_path.is_file():
        lic_text = lic_path.read_text(encoding="utf-8")
        if "MIT License" not in lic_text or "Copyright (c) 2026 Eric Ortiz" not in lic_text:
            findings.append("[LICENSE] LICENSE must contain MIT License and 'Copyright (c) 2026 Eric Ortiz'")

    # 3. Verify Package.swift zero third-party dependencies
    pkg_text = (root / "Package.swift").read_text(encoding="utf-8")
    if "dependencies: []" not in pkg_text or ".package(" in pkg_text:
        findings.append("[DEPS] Package.swift must declare dependencies: [] with zero external packages")

    # 4. Verify Stream Deck exporter bundles LICENSE-LUCIDE.txt
    deck_script = (root / "tools" / "export_streamdeck_profile.py").read_text(encoding="utf-8")
    if "LICENSE-LUCIDE.txt" not in deck_script:
        findings.append("[LICENSE] tools/export_streamdeck_profile.py must bundle LICENSE-LUCIDE.txt (ISC License)")

    # 5. Verify procedural icon generator has zero external raster assets
    icon_script = (root / "tools" / "generate_prism_icon.swift").read_text(encoding="utf-8")
    if re.search(r"\b(NSImage\(contentsOf|CGImageSourceCreateWithURL|Data\(contentsOf:)\b", icon_script):
        findings.append("[PROVENANCE] tools/generate_prism_icon.swift must generate 100% procedural CoreGraphics geometry")

    # 6. Full workspace PII, secret, local DB, legacy reference, and IP/copyleft scan
    spdx_checked = 0
    spdx_missing = 0
    all_files = iter_repo_files(root)

    for path in all_files:
        rel = str(path.relative_to(root))
        name = path.name

        if name in FORBIDDEN_DATA_FILENAMES or name.startswith(".env.") or path.suffix.lower() in FORBIDDEN_DATA_SUFFIXES:
            findings.append(f"[DATA] Forbidden local data or secret file in repo: {rel}")
            continue

        if path.suffix.lower() not in TEXT_SUFFIXES and name not in {"Justfile", "LICENSE", "README.md"}:
            continue

        try:
            text = path.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            continue

        # SPDX check across Sources/
        if path.relative_to(root).parts[0] == "Sources":
            expected_spdx = spdx_header_for(path)
            if expected_spdx is not None:
                spdx_checked += 1
                head = "\n".join(text.splitlines()[:5])
                if "SPDX-License-Identifier: MIT" not in head:
                    spdx_missing += 1
                    findings.append(f"[SPDX] Missing MIT SPDX header in {rel}")

        # Skip self-regex pattern lines in this audit script
        if path.resolve() == self_path:
            continue

        # PII & hardcoded macOS user paths
        if m := USER_PATH_RE.search(text):
            findings.append(f"[PII-PATH] Hardcoded macOS user path '{m.group(0)}' in {rel}")
        if PRIVATE_KEY_RE.search(text):
            findings.append(f"[SECRET] Private key block detected in {rel}")
        if m := TOKEN_RE.search(text):
            findings.append(f"[SECRET] API/access token pattern '{m.group(1)[:8]}...' in {rel}")
        if m := EMAIL_RE.search(text):
            findings.append(f"[PII-EMAIL] Email address '{m.group(0)}' in {rel}")
        if m := PHONE_RE.search(text):
            findings.append(f"[PII-PHONE] Phone-number pattern '{m.group(0)}' in {rel}")

        # Legacy upstream references
        for pat in LEGACY_PATTERNS:
            if m := pat.search(text):
                findings.append(f"[LEGACY] Legacy reference '{m.group(0)}' in {rel}")

        # Clean-room IP / copyleft scan across Sources/, Tests/, tools/
        top = path.relative_to(root).parts[0]
        if top in {"Sources", "Tests", "tools"}:
            if m := COPYLEFT_RE.search(text):
                findings.append(f"[COPYLEFT] Copyleft reference '{m.group(0)}' in code file {rel}")
            for cm in COPYRIGHT_RE.finditer(text):
                holder = cm.group(1).strip()
                allowed_lucide = (rel == "tools/export_streamdeck_profile.py") and (
                    "Lucide" in holder or "Cole Bemis" in holder
                )
                if "Eric Ortiz" not in holder and not allowed_lucide:
                    findings.append(f"[COPYRIGHT] Unexpected copyright banner 'Copyright (c) {holder}' in {rel}")

    if findings:
        print("❌ PrismWeb OSS Audit FAILED with the following findings:", file=sys.stderr)
        for item in findings:
            print(f"  - {item}", file=sys.stderr)
        return 1

    print(
        f"✅ PrismWeb OSS Audit PASSED: 0 PII leaks, 0 hardcoded user paths, "
        f"0 unlicensed/copyleft headers, 100% SPDX coverage ({spdx_checked}/{spdx_checked} source files)."
    )
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Audit & scrub PrismWeb for public MIT open-source release.")
    parser.add_argument("--fix-spdx", action="store_true", help="Prepend missing MIT SPDX headers to Sources/ files.")
    args = parser.parse_args()

    root = Path(__file__).resolve().parent.parent
    if args.fix_spdx:
        count = apply_spdx_headers(root)
        print(f"Applied MIT SPDX headers to {count} file(s) under Sources/.")
    return run_audit(root)


if __name__ == "__main__":
    raise SystemExit(main())
