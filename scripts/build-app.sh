#!/bin/bash
# Runs swift build -c release, then makes the build/Explorer.app bundle and signs it ad hoc.
# CONFIG=debug builds the bundle from a debug build (for snapshots and the harness).
# release is a universal binary with both Apple Silicon and Intel.
# ARCHS=arm64 or ARCHS=x86_64 builds a single architecture (the GitHub Actions release splits builds this way).
# SIGN_IDENTITY="Developer ID Application: ..." signs with that certificate and the hardened runtime (for notarization).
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
        [[ "$arch" == arm64 || "$arch" == x86_64 ]] || { echo "Unknown architecture: $arch" >&2; exit 1; }
        ARCH_FLAGS+=(--arch "$arch")
    done
fi
swift build -c "$CONFIG" --product Explorer ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
swift build -c "$CONFIG" --product ExplorerMountWorker ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN_DIR="$(swift build -c "$CONFIG" ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"

echo "==> Creating bundle: $APP"
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources" "$CONTENTS/Helpers"
cp "$BIN_DIR/Explorer" "$CONTENTS/MacOS/Explorer"
# Swift Build records the deployment target as the SDK version too (14.0), and AppKit then draws standard controls
# in the old style for compatibility. Record the SDK actually used so they follow the current system design.
MIN_OS="$(plutil -extract LSMinimumSystemVersion raw "$ROOT/Resources/Info.plist")"
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
# vtool warns that the signature is now invalid; the bundle is signed below.
vtool -set-build-version macos "$MIN_OS" "$SDK_VERSION" -replace -output "$CONTENTS/MacOS/Explorer" "$CONTENTS/MacOS/Explorer" \
    2> >(grep -v 'code signature will be invalid' >&2)
# Mount helper for network locations, started on demand.
cp "$BIN_DIR/ExplorerMountWorker" "$CONTENTS/Helpers/ExplorerMountWorker"
cp "$ROOT/Resources/Info.plist" "$CONTENTS/Info.plist"
if [[ -f "$ROOT/Resources/AppIcon.icns" ]]; then
    cp "$ROOT/Resources/AppIcon.icns" "$CONTENTS/Resources/AppIcon.icns"
fi
for lproj in "$ROOT"/Resources/*.lproj; do
    cp -R "$lproj" "$CONTENTS/Resources/"
done
printf 'APPL????' > "$CONTENTS/PkgInfo"
plutil -lint "$CONTENTS/Info.plist" >/dev/null

# Without a release SIGN_IDENTITY, use the local certificate made by scripts/make-signing-cert.sh.
# Signing with the same certificate keeps grants such as Full Disk Access across rebuilds.
LOCAL_IDENTITY="${LOCAL_SIGN_IDENTITY:-Explorer Local Signing}"
# Without the certificate, security exits with an error (CI and the like). Don't let pipefail stop here; fall back to ad hoc signing.
LOCAL_HASH="$(security find-certificate -c "$LOCAL_IDENTITY" -Z 2>/dev/null | awk '/SHA-1 hash:/ {print $3; exit}' || true)"

# The helper is signed first with the same identity; the app's signature then seals it.
HELPER="$CONTENTS/Helpers/ExplorerMountWorker"
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
    echo "==> Signing: $SIGN_IDENTITY"
    codesign --force --sign "$SIGN_IDENTITY" --options runtime --timestamp "$HELPER"
    codesign --force --sign "$SIGN_IDENTITY" --options runtime --timestamp "$APP"
elif [[ -n "$LOCAL_HASH" ]]; then
    echo "==> Signing with local certificate: $LOCAL_IDENTITY"
    codesign --force --sign "$LOCAL_HASH" --timestamp=none "$HELPER"
    codesign --force --sign "$LOCAL_HASH" --timestamp=none "$APP"
else
    echo "==> Ad hoc signing"
    codesign --force --sign - --timestamp=none "$HELPER"
    codesign --force --sign - --timestamp=none "$APP"
fi
codesign --verify --strict "$HELPER"
codesign --verify --strict "$APP"

echo "==> Done: $APP"
