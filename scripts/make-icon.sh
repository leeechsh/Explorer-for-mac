#!/bin/bash
# scripts/make-icon.swift 로 앱 아이콘을 크기마다 그려 Resources/AppIcon.icns 와 docs/images/icon.png 를 만든다.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
SET="$WORK/AppIcon.iconset"
mkdir -p "$SET"
# 1024 로 한 번 컴파일해 두고 크기마다 다시 그린다 (축소 이미지보다 작은 크기가 또렷하다).
swiftc -O "$ROOT/scripts/make-icon.swift" -o "$WORK/make-icon" 2>/dev/null
for size in 16 32 128 256 512; do
    "$WORK/make-icon" "$SET/icon_${size}x${size}.png" "$size"
    "$WORK/make-icon" "$SET/icon_${size}x${size}@2x.png" "$((size * 2))"
done
iconutil -c icns "$SET" -o "$ROOT/Resources/AppIcon.icns"
cp "$SET/icon_256x256.png" "$ROOT/docs/images/icon.png"
echo "==> 만듦: Resources/AppIcon.icns, docs/images/icon.png"
