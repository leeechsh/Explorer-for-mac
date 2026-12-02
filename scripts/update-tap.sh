#!/bin/bash
# Homebrew tap(vp-k/homebrew-tap) 의 cask 를 GitHub 릴리스에 올린 버전으로 맞춘다.
# 사용: scripts/update-tap.sh 1.2.1
# 해시는 로컬 빌드가 아니라 실제로 올라간 릴리스 파일에서 계산한다.
set -euo pipefail

VERSION="${1:?버전을 주세요. 예: scripts/update-tap.sh 1.2.1}"
REPO="vp-k/explorer-for-mac"
TAP="vp-k/homebrew-tap"
CASK="Casks/explorer-for-mac.rb"
ASSET="Explorer-$VERSION.zip"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "==> 릴리스 파일 받기: v$VERSION/$ASSET"
gh release download "v$VERSION" --repo "$REPO" --pattern "$ASSET" --dir "$WORK"
SHA="$(shasum -a 256 "$WORK/$ASSET" | cut -d' ' -f1)"
echo "    sha256 $SHA"

echo "==> tap 갱신"
gh repo clone "$TAP" "$WORK/tap" -- --quiet
cd "$WORK/tap"
sed -i '' -E "s/^  version \".*\"/  version \"$VERSION\"/" "$CASK"
sed -i '' -E "s/^  sha256 \".*\"/  sha256 \"$SHA\"/" "$CASK"
if git diff --quiet; then
    echo "==> 이미 최신입니다."
    exit 0
fi
git diff --stat
git commit -qam "explorer-for-mac $VERSION"
git push -q
echo "==> 완료: brew upgrade --cask explorer-for-mac 로 $VERSION 을 받을 수 있습니다."
