#!/bin/bash
# Builds the release bundle and makes a distribution zip in build/.
# With SIGN_IDENTITY and NOTARY_PROFILE (a name saved with notarytool store-credentials),
# signs with Developer ID, notarizes, staples the ticket to the app and rebuilds the zip.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

scripts/build-app.sh
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
ZIP="$ROOT/build/Explorer-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent build/Explorer.app "$ZIP"
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    [[ -n "${SIGN_IDENTITY:-}" ]] || { echo "NOTARY_PROFILE must be used with SIGN_IDENTITY" >&2; exit 1; }
    echo "==> Requesting notarization"
    xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple build/Explorer.app
    rm -f "$ZIP"
    ditto -c -k --sequesterRsrc --keepParent build/Explorer.app "$ZIP"
    spctl --assess --type execute --verbose build/Explorer.app
fi
shasum -a 256 "$ZIP"
echo "==> To release, push a v$VERSION tag and GitHub Actions builds it (.github/workflows/release.yml)."
