#!/usr/bin/env bash
set -euo pipefail

CONFIG="${1:-release}"
ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="PrismWeb"
APP_BUNDLE="${ROOT}/build/${APP_NAME}.app"
CONTENTS="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS}/MacOS"
RESOURCES_DIR="${CONTENTS}/Resources"
FRAMEWORKS_DIR="${CONTENTS}/Frameworks"

echo "==> Building ${APP_NAME} (${CONFIG})..."
swift build --configuration "${CONFIG}" -Xswiftc -strict-concurrency=complete -Xswiftc -warnings-as-errors

BIN_PATH="$(swift build --configuration "${CONFIG}" --show-bin-path)/${APP_NAME}"
if [[ ! -x "${BIN_PATH}" ]]; then
    echo "❌ Expected executable not found at ${BIN_PATH}"
    exit 1
fi

echo "==> Generating Smoked-Obsidian Spectral Prism AppIcon.icns..."
mkdir -p "${ROOT}/build"
swift "${ROOT}/tools/generate_prism_icon.swift" \
    --out "${ROOT}/build/AppIcon.icns" \
    --preview "${ROOT}/build/prism_icon_preview.png"

echo "==> Assembling ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}" "${FRAMEWORKS_DIR}"

cp "${BIN_PATH}" "${MACOS_DIR}/${APP_NAME}"
cp "${ROOT}/Info.plist" "${CONTENTS}/Info.plist"
cp "${ROOT}/PrismWeb.sdef" "${RESOURCES_DIR}/PrismWeb.sdef"
cp "${ROOT}/build/AppIcon.icns" "${RESOURCES_DIR}/AppIcon.icns"

# Compile default.metallib AOT when Xcode Metal toolchain is installed; runtime kernels.metal remains bundled as fallback
if xcrun -sdk macosx metal --version >/dev/null 2>&1 && xcrun -sdk macosx metallib --version >/dev/null 2>&1; then
    echo "==> Compiling AOT default.metallib..."
    xcrun -sdk macosx metal -Wall -Werror -std=metal3.1 \
        -I "${ROOT}/Sources/ComputeMetal/include" \
        -c "${ROOT}/Sources/ComputeMetal/kernels.metal" \
        -o "${ROOT}/build/kernels.air"
    xcrun -sdk macosx metallib "${ROOT}/build/kernels.air" -o "${RESOURCES_DIR}/default.metallib"
    rm -f "${ROOT}/build/kernels.air"
fi

# Copy SwiftPM resource bundles (e.g., PrismWeb_ComputeMetal.bundle)
BIN_DIR="$(dirname "${BIN_PATH}")"
for bundle in "${BIN_DIR}"/*.bundle; do
    if [[ -d "${bundle}" ]]; then
        cp -R "${bundle}" "${RESOURCES_DIR}/"
    fi
done

# Rewrite any linked Homebrew dylibs (/opt/homebrew or /usr/local) to @rpath inside Contents/Frameworks
LINKED_BREW="$(otool -L "${MACOS_DIR}/${APP_NAME}" | awk '/\/opt\/homebrew\/|\/usr\/local\/opt\// {print $1}' || true)"
if [[ -n "${LINKED_BREW}" ]]; then
    echo "==> Rewriting Homebrew dynamic libraries to @rpath..."
    install_name_tool -add_rpath "@executable_path/../Frameworks" "${MACOS_DIR}/${APP_NAME}" 2>/dev/null || true
    while IFS= read -r dylib; do
        [[ -z "${dylib}" ]] && continue
        base="$(basename "${dylib}")"
        if [[ -f "${dylib}" ]]; then
            cp -f "${dylib}" "${FRAMEWORKS_DIR}/${base}"
            chmod u+w "${FRAMEWORKS_DIR}/${base}"
            install_name_tool -id "@rpath/${base}" "${FRAMEWORKS_DIR}/${base}"
            install_name_tool -change "${dylib}" "@rpath/${base}" "${MACOS_DIR}/${APP_NAME}"
        fi
    done <<< "${LINKED_BREW}"
fi

echo "==> Applying ad-hoc Hardened Runtime signature..."
codesign --force --deep --sign - \
    --entitlements "${ROOT}/PrismWeb.entitlements" \
    --options runtime \
    "${APP_BUNDLE}"

echo "==> Verifying strict bundle signature & plist..."
codesign --verify --deep --strict --verbose=2 "${APP_BUNDLE}"
plutil -lint "${CONTENTS}/Info.plist" >/dev/null
xmllint --noout "${RESOURCES_DIR}/PrismWeb.sdef"

echo "✅ Bundle ready & verified: ${APP_BUNDLE}"
