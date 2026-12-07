#!/bin/bash
# 앱을 끌어다 놓는 설치용 DMG 를 만든다: Explorer.app 과 응용 프로그램 폴더 바로가기.
# 사용: scripts/make-dmg.sh build/Explorer.app dist/Explorer-1.4.0-arm64.dmg "Explorer 1.4.0"
set -euo pipefail

APP="${1:?앱 경로를 주세요}"
OUT="${2:?만들 DMG 경로를 주세요}"
VOLUME="${3:-Explorer}"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$OUT"
# CI 에서는 hdiutil 이 가끔 "Resource busy" 로 실패한다. 몇 번 다시 해 본다.
for attempt in 1 2 3 4 5; do
    if hdiutil create -volname "$VOLUME" -srcfolder "$STAGE" -ov -format UDZO -fs HFS+ "$OUT" >/dev/null; then
        echo "==> 만듦: $OUT"
        exit 0
    fi
    echo "hdiutil 실패 ($attempt), 다시 시도" >&2
    sleep $((attempt * 3))
done
exit 1
