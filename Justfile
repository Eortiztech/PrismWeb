set shell := ["bash", "-euo", "pipefail", "-c"]

default:
    @just --list

# Mandatory deterministic verification gate
verify: arch-check c-check metal-check oracle-check build test test-asan
    @echo "✅ All PrismWeb deterministic verification gates passed."

# Enforce ADR-0001 architectural straightjacket, zero third-party deps, zero IPC bridges & UI camouflage
arch-check:
    @echo "==> [Arch] Verifying Zen Repository Architecture & UI camouflage..."
    @test -f AGENTS.md
    @test -f docs/glossary.md
    @test -f docs/coding-standards.md
    @test -f docs/adr/0001-zen-native-architecture.md
    @test -f docs/adr/0002-native-libmpv-media-pipeline.md
    @plutil -lint Info.plist >/dev/null
    @plutil -lint PrismWeb.entitlements >/dev/null
    @xmllint --noout PrismWeb.sdef
    @if grep -rnE '\.package\(' Package.swift; then \
        echo "❌ Straightjacket violation: third-party packages forbidden in Package.swift"; exit 1; \
    fi
    @if grep -rnE '^\s*import\s+(WebKit|CoreC|ComputeMetal|Metal|MetalKit)\b' Sources/AppUI/; then \
        echo "❌ DAG violation: Sources/AppUI must not import WebKit, CoreC, ComputeMetal, or Metal"; exit 1; \
    fi
    @if find Sources/AppUI -type f \( -name '*.html' -o -name '*.htm' -o -name '*.css' -o -name '*.js' -o -name '*.ts' \) | grep -q .; then \
        echo "❌ Straightjacket violation: HTML/CSS/JS chrome files forbidden in Sources/AppUI"; exit 1; \
    fi
    @if grep -rnE '(#import|@import|Foundation|Cocoa|AppKit|WebKit)' Sources/CoreC/; then \
        echo "❌ CoreC purity violation: Apple/ObjC imports forbidden in Sources/CoreC"; exit 1; \
    fi
    @if grep -rnE '\b(malloc|calloc|realloc|free|strdup|pthread_|mtx_|fopen|fclose|printf|fprintf|puts)\b' Sources/CoreC/*.c; then \
        echo "❌ CoreC zero-alloc violation: heap allocs, locks, or stdio I/O forbidden in Sources/CoreC/*.c"; exit 1; \
    fi
    @if grep -rnE '\b(WKScriptMessageHandler|addScriptMessageHandler)\b' Sources/; then \
        echo "❌ Anti-JS-Shield violation: WKScriptMessageHandler / addScriptMessageHandler forbidden"; exit 1; \
    fi
    @python3 -c 'import pathlib, re, sys; forbidden = re.compile(r"(vault|password|secret|hidden|private|incognito|stealth|credential|🕶️|🔒|🔐|🗝️)", re.I); hits = [(str(p), m.group(0)) for p in pathlib.Path("Sources/AppUI").glob("*.swift") for lit in re.findall(r"\"(?:\\.|[^\"\\])*\"", p.read_text(encoding="utf-8")) for m in [forbidden.search(lit)] if m]; print("\n".join(f"❌ UI camouflage violation in {f}: {w}" for f, w in hits)) if hits else None; sys.exit(1 if hits else 0)'
    @echo "✓ Architectural straightjacket intact."

# Pure C17 strictness (-Wall -Wextra -Werror -Wpedantic -Wconversion)
c-check:
    @echo "==> [CoreC] Checking pure C17 strictness..."
    @for f in Sources/CoreC/*.c; do \
        clang -std=c17 -Wall -Wextra -Werror -Wpedantic -Wconversion -I Sources/CoreC/include -fsyntax-only "$f"; \
    done
    @for h in Sources/CoreC/include/*.h; do \
        clang -std=c17 -Wall -Wextra -Werror -Wpedantic -Wconversion -I Sources/CoreC/include -x c -fsyntax-only "$h"; \
    done
    @clang -std=c17 -Wall -Wextra -Werror -Wpedantic -Wconversion -I Sources/ComputeMetal/include -x c -fsyntax-only Sources/ComputeMetal/include/shader_types.h
    @clang -std=c17 -Wall -Wextra -Werror -Wpedantic -Wconversion -I Sources/ComputeMetal/include -x c -fsyntax-only Sources/ComputeMetal/include/overlay_types.h
    @echo "✓ Pure C17 & Metal ABI headers passed."

# Metal shader compilation check
metal-check:
    @echo "==> [ComputeMetal] Verifying Metal shaders..."
    @if xcrun -sdk macosx metal --version >/dev/null 2>&1; then \
        mkdir -p .build/metal-check; \
        xcrun -sdk macosx metal -Wall -Werror -std=metal3.1 -I Sources/ComputeMetal/include -c Sources/ComputeMetal/kernels.metal -o .build/metal-check/kernels.air; \
        echo "✓ Metal shaders AOT-compiled cleanly."; \
    else \
        swift test --filter computeMetalShadersAndSharedUniformABI; \
        echo "✓ Metal shaders runtime-compiled and GPU-verified cleanly."; \
    fi

# Deterministic Python 3 verification oracle
oracle-check:
    @echo "==> [Oracle] Running deterministic Python 3 verification oracle..."
    @python3 tools/verify_oracle.py

# Open-source PII, secrets, clean-room provenance & SPDX audit
oss-audit:
    @echo "==> [OSS] Running open-source PII, license & SPDX audit..."
    @python3 tools/oss_audit_scrub.py

# Strict Swift 6 concurrency build with warnings as errors
build:
    @echo "==> [Build] Building PrismWeb with Swift 6 strict concurrency..."
    swift build -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors

# Standard Swift test suite
test:
    @echo "==> [Test] Running Swift 6 test suite..."
    swift test

# AddressSanitizer Swift test suite
test-asan:
    @echo "==> [ASan] Running AddressSanitizer test suite..."
    swift test --sanitize address

# Assemble signed/entitled macOS PrismWeb.app with deterministic Prism AppIcon.icns
bundle config="release":
    ./build.sh {{config}}

# Build drag-and-drop macOS Disk Image (.dmg) with PrismWeb.app and /Applications shortcut
dmg config="release":
    ./build.sh {{config}}
    ./tools/package_dmg.sh {{config}}

# Export Smoked-Obsidian + Cyan-to-Magenta Stream Deck icon pack
export-deck out="build/StreamDeck":
    python3 tools/export_streamdeck_profile.py --out {{out}}

clean:
    swift package clean
    rm -rf .build/metal-check build/PrismWeb.app build/dmg-staging build/*.dmg build/*.sha256
