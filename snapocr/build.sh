#!/usr/bin/env bash
set -euo pipefail

# NOTE: Builds SnapOCR DMGs locally inside snapocr/build/ ONLY.
# Does NOT install to /Applications and does NOT launch the app.

APP_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "$APP_DIR/.." && pwd)"
VERSION="1.0.0"
APP_NAME="SnapOCR"
BUNDLE_ID="com.andl4l.snapocr"
BUILD_DIR="$APP_DIR/build"
TMP_DIR="$(mktemp -d)"

cleanup() { rm -rf "$TMP_DIR"; }
trap cleanup EXIT

mkdir -p "$BUILD_DIR"

echo "==> Generating SnapOCR icon..."
BASE_PNG="$TMP_DIR/icon_1024.png"
ICONSET="$TMP_DIR/AppIcon.iconset"
mkdir -p "$ICONSET"
swift "$ROOT_DIR/scripts/make_icon.swift" snapocr "$BASE_PNG"
for sz in 16 32 128 256 512; do
  sips -z "$sz" "$sz" "$BASE_PNG" --out "$ICONSET/icon_${sz}x${sz}.png" >/dev/null
  sz2=$((sz * 2))
  sips -z "$sz2" "$sz2" "$BASE_PNG" --out "$ICONSET/icon_${sz}x${sz}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$TMP_DIR/AppIcon.icns"

build_arch() {
  local ARCH="$1"
  local TARGET="${ARCH}-apple-macosx13.0"
  local BIN_PATH="$TMP_DIR/${APP_NAME}-${ARCH}"
  local WORK_DIR="$TMP_DIR/stage-${ARCH}"
  local APP_BUNDLE="$WORK_DIR/${APP_NAME}.app"
  local DMG_PATH="$BUILD_DIR/${APP_NAME}-${VERSION}-${ARCH}.dmg"

  echo "==> Compiling ${APP_NAME} for ${TARGET}..."
  swiftc -O -target "$TARGET" \
    -framework Cocoa -framework SwiftUI -framework Vision -framework Carbon \
    "$APP_DIR"/Sources/*.swift \
    -o "$BIN_PATH"

  mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
  cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/${APP_NAME}"
  chmod +x "$APP_BUNDLE/Contents/MacOS/${APP_NAME}"
  cp "$TMP_DIR/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

  cat > "$APP_BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>${APP_NAME}</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>${BUNDLE_ID}</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>${APP_NAME}</string>
  <key>CFBundleDisplayName</key>
  <string>${APP_NAME}</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${VERSION}</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSScreenCaptureUsageDescription</key>
  <string>SnapOCR needs screen recording permission to capture and recognize text from your selected region offline.</string>
</dict>
</plist>
PLIST

  codesign --force --deep --sign - "$APP_BUNDLE"
  codesign --verify --deep --strict "$APP_BUNDLE"
  file "$APP_BUNDLE/Contents/MacOS/${APP_NAME}"

  local STAGING="$TMP_DIR/dmg_${ARCH}"
  mkdir -p "$STAGING"
  cp -R "$APP_BUNDLE" "$STAGING/"
  ln -s /Applications "$STAGING/Applications"
  cat > "$STAGING/How to Install.txt" <<TXT
SnapOCR v${VERSION} (${ARCH}) — Offline Screenshot OCR for macOS
===============================================================

1. Drag SnapOCR.app into Applications.
2. Launch it and press Cmd+Shift+2 (or click the menu bar icon).
3. Grant Screen Recording permission once when macOS asks.

First launch (ad-hoc signed):
Right-click SnapOCR.app -> Open, or run:
  xattr -cr /Applications/SnapOCR.app

Website: https://andl4l.github.io/mac-suite/snapocr/
GitHub:  https://github.com/Andl4l/mac-suite
TXT

  rm -f "$DMG_PATH"
  hdiutil create -volname "$APP_NAME" -srcfolder "$STAGING" -ov -format UDZO -imagekey zlib-level=9 "$DMG_PATH"
  hdiutil verify "$DMG_PATH" >/dev/null
}

build_arch "arm64"
build_arch "x86_64"

echo "==> SHA256:"
shasum -a 256 "$BUILD_DIR/${APP_NAME}-${VERSION}-arm64.dmg" "$BUILD_DIR/${APP_NAME}-${VERSION}-x86_64.dmg"
ls -lh "$BUILD_DIR/${APP_NAME}-${VERSION}-arm64.dmg" "$BUILD_DIR/${APP_NAME}-${VERSION}-x86_64.dmg"
echo "SNAPOCR_BUILD_OK"
