#!/bin/bash
# Makes a drag-to-install DMG: Explorer.app and a shortcut to the Applications folder.
# Usage: scripts/make-dmg.sh build/Explorer.app dist/Explorer-1.4.0-arm64.dmg "Explorer 1.4.0"
set -euo pipefail

APP="${1:?Give the app path}"
OUT="${2:?Give the DMG path to create}"
VOLUME="${3:-Explorer}"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$OUT"
# On CI, hdiutil sometimes fails with "Resource busy". Retry a few times.
for attempt in 1 2 3 4 5; do
    if hdiutil create -volname "$VOLUME" -srcfolder "$STAGE" -ov -format UDZO -fs HFS+ "$OUT" >/dev/null; then
        echo "==> Created: $OUT"
        exit 0
    fi
    echo "hdiutil failed ($attempt), retrying" >&2
    sleep $((attempt * 3))
done
exit 1
