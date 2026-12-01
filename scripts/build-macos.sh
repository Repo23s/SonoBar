#!/bin/bash
# Builds an ad-hoc signed SonoBar.app for Apple Silicon, macOS 14+.
# Does not use an Apple Developer certificate and does not notarize.
set -euo pipefail

APP_NAME="SonoBar"
BUNDLE_ID="com.repo23s.sonobar"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SDK_PATH="$(xcrun --show-sdk-path)"
echo "Building $APP_NAME for arm64…"

mapfile -t SOURCES < <(find Sources -name '*.swift' | sort)

swiftc -parse-as-library \
  -O \
  -target arm64-apple-macosx14.0 \
  -sdk "$SDK_PATH" \
  -framework IOBluetooth \
  -framework CoreBluetooth \
  -framework ServiceManagement \
  -framework AppKit \
  -framework SwiftUI \
  "${SOURCES[@]}" \
  -o "$APP_NAME"

echo "Creating app bundle…"
rm -rf "$APP_NAME.app"
mkdir -p "$APP_NAME.app/Contents/MacOS" "$APP_NAME.app/Contents/Resources"
mv "$APP_NAME" "$APP_NAME.app/Contents/MacOS/$APP_NAME"
cp Sources/SonoBarApp/Resources/Info.plist "$APP_NAME.app/Contents/Info.plist"

echo "Ad-hoc signing…"
codesign --force --sign - \
  --identifier "$BUNDLE_ID" \
  "$APP_NAME.app"
codesign --verify --verbose "$APP_NAME.app"

echo "Built $ROOT/$APP_NAME.app"
