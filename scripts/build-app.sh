#!/bin/bash
# Builds a universal (Apple Silicon + Intel) MacDraw.app into ./build
# Usage: scripts/build-app.sh            (version from the latest git tag)
#        VERSION=1.2.3 scripts/build-app.sh

set -euo pipefail
cd "$(dirname "$0")/.."

if [[ -z "${VERSION:-}" ]]; then
  VERSION=$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//' || true)
fi
VERSION="${VERSION:-0.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"

echo "==> Building MacDraw $VERSION ($BUILD_NUMBER), universal"
swift build -c release --arch arm64 --arch x86_64

BIN=".build/apple/Products/Release/MacDraw"
if [[ ! -f "$BIN" ]]; then
  BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/MacDraw"
fi

APP="build/MacDraw.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/MacDraw"
sed -e "s/__VERSION__/$VERSION/g" -e "s/__BUILD__/$BUILD_NUMBER/g" Resources/Info.plist > "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "==> Generating icon"
if swift scripts/make-icon.swift build/AppIcon.iconset && \
   iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"; then
  rm -rf build/AppIcon.iconset
else
  echo "warning: icon generation failed, continuing without an icon" >&2
fi

echo "==> Ad-hoc signing"
codesign --force --deep --sign - "$APP"

echo "==> Architectures: $(lipo -archs "$APP/Contents/MacOS/MacDraw")"
echo "==> Built $APP"
