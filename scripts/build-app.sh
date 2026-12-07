#!/bin/bash
# swift build -c release 후 build/Explorer.app 번들을 만들고 ad-hoc 서명한다.
# CONFIG=debug 로 실행하면 디버그 빌드로 번들을 만든다 (스냅숏·하네스 확인용).
# release 는 Apple Silicon 과 Intel 을 함께 담은 유니버설 바이너리다.
# ARCHS=arm64 또는 ARCHS=x86_64 로 한 아키텍처만 빌드할 수 있다 (GitHub Actions 릴리스가 이렇게 나눠 만든다).
# SIGN_IDENTITY="Developer ID Application: ..." 를 주면 그 인증서와 hardened runtime 으로 서명한다 (공증용).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP="$ROOT/build/Explorer.app"
CONTENTS="$APP/Contents"

CONFIG="${CONFIG:-release}"
echo "==> swift build -c $CONFIG"
ARCH_FLAGS=()
if [[ "$CONFIG" == release ]]; then
    for arch in ${ARCHS:-arm64 x86_64}; do
        [[ "$arch" == arm64 || "$arch" == x86_64 ]] || { echo "알 수 없는 아키텍처: $arch" >&2; exit 1; }
        ARCH_FLAGS+=(--arch "$arch")
    done
fi
swift build -c "$CONFIG" --product Explorer ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN_DIR="$(swift build -c "$CONFIG" ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"

echo "==> 번들 생성: $APP"
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$BIN_DIR/Explorer" "$CONTENTS/MacOS/Explorer"
cp "$ROOT/Resources/Info.plist" "$CONTENTS/Info.plist"
if [[ -f "$ROOT/Resources/AppIcon.icns" ]]; then
    cp "$ROOT/Resources/AppIcon.icns" "$CONTENTS/Resources/AppIcon.icns"
fi
for lproj in "$ROOT"/Resources/*.lproj; do
    cp -R "$lproj" "$CONTENTS/Resources/"
done
printf 'APPL????' > "$CONTENTS/PkgInfo"
plutil -lint "$CONTENTS/Info.plist" >/dev/null

# 배포용 SIGN_IDENTITY 가 없으면 scripts/make-signing-cert.sh 로 만든 로컬 인증서를 쓴다.
# 같은 인증서로 서명해야 다시 빌드해도 전체 디스크 접근 권한 같은 허용이 유지된다.
LOCAL_IDENTITY="${LOCAL_SIGN_IDENTITY:-Explorer Local Signing}"
# 인증서가 없으면 security 가 오류로 끝난다 (CI 등). pipefail 에 걸려 멈추지 않고 ad-hoc 서명으로 넘어가게 한다.
LOCAL_HASH="$(security find-certificate -c "$LOCAL_IDENTITY" -Z 2>/dev/null | awk '/SHA-1 hash:/ {print $3; exit}' || true)"

if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    echo "==> 서명: $SIGN_IDENTITY"
    codesign --force --sign "$SIGN_IDENTITY" --options runtime --timestamp "$APP"
elif [[ -n "$LOCAL_HASH" ]]; then
    echo "==> 로컬 인증서 서명: $LOCAL_IDENTITY"
    codesign --force --sign "$LOCAL_HASH" --timestamp=none "$APP"
else
    echo "==> ad-hoc 서명"
    codesign --force --sign - --timestamp=none "$APP"
fi
codesign --verify --strict "$APP"

echo "==> 완료: $APP"
