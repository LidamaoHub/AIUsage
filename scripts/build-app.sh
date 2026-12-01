#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"
mkdir -p "$PWD/dist"
FINAL_DIR="$PWD/dist/额度观察.app"
STAGING_DIR="$(mktemp -d "$PWD/dist/.quota-build.XXXXXX")"
trap 'rm -rf "$STAGING_DIR"' EXIT
APP_DIR="$STAGING_DIR/额度观察.app"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Helpers" "$APP_DIR/Contents/Resources"
cp "$BIN_DIR/QuotaObserver" "$APP_DIR/Contents/MacOS/QuotaObserver"
cp "$BIN_DIR/QuotaAction" "$APP_DIR/Contents/Helpers/QuotaAction"
cp Resources/Info.plist "$APP_DIR/Contents/Info.plist"
cp docs/THIRD_PARTY.txt "$APP_DIR/Contents/Resources/THIRD_PARTY.txt"
cp LICENSE NOTICE "$APP_DIR/Contents/Resources/"
if [ -f Resources/AppIcon.icns ]; then cp Resources/AppIcon.icns "$APP_DIR/Contents/Resources/AppIcon.icns"; fi
codesign --force --sign - "$APP_DIR/Contents/Helpers/QuotaAction"
codesign --force --sign - "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"
if [ -d "$FINAL_DIR" ]; then mv "$FINAL_DIR" "$STAGING_DIR/previous.app"; fi
if ! mv "$APP_DIR" "$FINAL_DIR"; then
    if [ -d "$STAGING_DIR/previous.app" ]; then mv "$STAGING_DIR/previous.app" "$FINAL_DIR"; fi
    exit 1
fi
echo "$FINAL_DIR"
