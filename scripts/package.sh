#!/bin/bash
# Build a complete Lyria.app (binary + AppIcon + Assets.car) into the repo root.
# Do not use `swift build` + binary-only copy — that skips the asset catalog.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIGURATION="${1:-Release}"
DERIVED="${PWD}/.derivedData"
PRODUCT="${DERIVED}/Build/Products/${CONFIGURATION}/Lyria.app"
DEST="${PWD}/Lyria.app"

xcodebuild \
  -scheme Lyria \
  -configuration "${CONFIGURATION}" \
  -derivedDataPath "${DERIVED}" \
  build

test -f "${PRODUCT}/Contents/Resources/AppIcon.icns"
test -f "${PRODUCT}/Contents/Resources/Assets.car"

rm -rf "${DEST}"
ditto "${PRODUCT}" "${DEST}"
# Refresh Launch Services / Finder icon cache for this path.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "${DEST}" >/dev/null 2>&1 || true

echo "Packaged ${DEST}"
ls -la "${DEST}/Contents/Resources/"
plutil -p "${DEST}/Contents/Info.plist" | grep -E 'Icon|Display|Identifier' || true
