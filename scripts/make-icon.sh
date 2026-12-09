#!/bin/bash
# Draws the app icon at each size with scripts/make-icon.swift and makes Resources/AppIcon.icns and docs/images/icon.png.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
SET="$WORK/AppIcon.iconset"
mkdir -p "$SET"
# Compile once at 1024, then redraw for each size (small sizes stay sharper than scaled-down images).
swiftc -O "$ROOT/scripts/make-icon.swift" -o "$WORK/make-icon" 2>/dev/null
for size in 16 32 128 256 512; do
    "$WORK/make-icon" "$SET/icon_${size}x${size}.png" "$size"
    "$WORK/make-icon" "$SET/icon_${size}x${size}@2x.png" "$((size * 2))"
done
iconutil -c icns "$SET" -o "$ROOT/Resources/AppIcon.icns"
cp "$SET/icon_256x256.png" "$ROOT/docs/images/icon.png"
echo "==> Created: Resources/AppIcon.icns, docs/images/icon.png"
