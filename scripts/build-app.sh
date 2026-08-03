#!/usr/bin/env bash
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${1:-0.1.0}"
ARCH="$(uname -m)"
OUTPUT_ROOT="$PROJECT_ROOT/dist/MediaBridge-$VERSION-macos-$ARCH"
APP="$OUTPUT_ROOT/MediaBridge.app"
BUILD_ROOT="$(mktemp -d /private/tmp/mediabridge-spm-build.XXXXXX)"

cleanup() {
  rm -rf "$BUILD_ROOT"
}
trap cleanup EXIT

if [[ -e "$OUTPUT_ROOT" ]]; then
  echo "Refusing to overwrite existing output: $OUTPUT_ROOT" >&2
  exit 2
fi

export SWIFT_MODULECACHE_PATH="$BUILD_ROOT/module-cache"
export CLANG_MODULE_CACHE_PATH="$BUILD_ROOT/clang-cache"

swift build --package-path "$PROJECT_ROOT" --scratch-path "$BUILD_ROOT" --disable-sandbox -c release --product MediaBridge
BIN_PATH="$(swift build --package-path "$PROJECT_ROOT" --scratch-path "$BUILD_ROOT" --disable-sandbox -c release --show-bin-path)"

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_PATH/MediaBridge" "$APP/Contents/MacOS/MediaBridge"
cp "$PROJECT_ROOT/Packaging/Info.plist" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
ICON_INFO="$OUTPUT_ROOT/AppIcon-Info.plist"
xcrun actool "$PROJECT_ROOT/Packaging/Assets.xcassets" \
  --compile "$APP/Contents/Resources" \
  --platform macosx \
  --minimum-deployment-target 14.0 \
  --app-icon AppIcon \
  --output-partial-info-plist "$ICON_INFO"
if [[ -f "$APP/Contents/Resources/AppIcon.icns" ]]; then
  /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist" 2>/dev/null || true
fi
if [[ -d "$BIN_PATH/MediaBridge_MediaBridgeApp.bundle" ]]; then
  cp -R "$BIN_PATH/MediaBridge_MediaBridgeApp.bundle" "$APP/Contents/Resources/"
fi

codesign --force --sign - --timestamp=none "$APP"
codesign --verify --deep --strict "$APP"

mkdir -p "$OUTPUT_ROOT/checksums"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$OUTPUT_ROOT/MediaBridge-$VERSION-macos-$ARCH.zip"
(
  cd "$OUTPUT_ROOT"
  shasum -a 256 "MediaBridge.app/Contents/MacOS/MediaBridge" > "checksums/SHA256SUMS.txt"
  shasum -a 256 "MediaBridge-$VERSION-macos-$ARCH.zip" >> "checksums/SHA256SUMS.txt"
)
if [[ -f "$ICON_INFO" ]]; then
  rm -f "$ICON_INFO"
fi

echo "$OUTPUT_ROOT"
