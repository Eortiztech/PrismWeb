#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Eric Ortiz
#
# Packages PrismWeb.app into a drag-and-drop macOS Disk Image (.dmg)
# containing PrismWeb.app alongside a symbolic link to /Applications.

set -euo pipefail

CONFIG="${1:-release}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="PrismWeb"
APP_BUNDLE="${ROOT}/build/${APP_NAME}.app"
ARCH="$(uname -m)"
STAGING_DIR="${ROOT}/build/dmg-staging"
DMG_NAME="${APP_NAME}-macOS-${ARCH}.dmg"
DMG_PATH="${ROOT}/build/${DMG_NAME}"
SHA_PATH="${DMG_PATH}.sha256"

if [[ ! -d "${APP_BUNDLE}" ]]; then
    echo "==> ${APP_BUNDLE} not found; building (${CONFIG})..."
    "${ROOT}/build.sh" "${CONFIG}"
fi

echo "==> Preparing drag-and-drop DMG staging folder..."
rm -rf "${STAGING_DIR}" "${DMG_PATH}" "${SHA_PATH}"
mkdir -p "${STAGING_DIR}"

# Preserve bundle extended attributes, resources, and ad-hoc Hardened Runtime signature
ditto "${APP_BUNDLE}" "${STAGING_DIR}/${APP_NAME}.app"

# Create standard /Applications drop-target symlink for Finder drag-and-drop
ln -s /Applications "${STAGING_DIR}/Applications"

cat > "${STAGING_DIR}/READ ME - First Launch.txt" <<'EOF'
PrismWeb — macOS Installation Guide
===================================

1. Drag "PrismWeb.app" onto the "Applications" folder shortcut in this window.
2. Open /Applications and launch PrismWeb.

Note on macOS Gatekeeper (Open-Source Ad-Hoc Signature):
Because PrismWeb is distributed as an independent open-source binary without a
paid Apple notarization certificate, macOS may show an "unidentified developer"
prompt on first launch. To open it:
  • Control-click (or Right-click) PrismWeb.app in /Applications -> click "Open", OR
  • Run once in Terminal:
      xattr -cr /Applications/PrismWeb.app
EOF

echo "==> Creating compressed UDZO disk image: ${DMG_PATH}..."
hdiutil create \
    -volname "${APP_NAME}" \
    -srcfolder "${STAGING_DIR}" \
    -ov \
    -format UDZO \
    "${DMG_PATH}" >/dev/null

rm -rf "${STAGING_DIR}"

(cd "${ROOT}/build" && shasum -a 256 "${DMG_NAME}" > "${SHA_PATH}")

echo "✅ Drag-and-drop installer ready: ${DMG_PATH}"
echo "   SHA-256: $(cat "${SHA_PATH}")"
