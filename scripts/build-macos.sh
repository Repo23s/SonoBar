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

# macOS runners ship Bash 3.2, which has no mapfile.
SOURCES=()
while IFS= read -r file; do
  SOURCES+=("$file")
done < <(find Sources -name '*.swift' | sort)
if [[ ${#SOURCES[@]} -eq 0 ]]; then
  echo "No Swift sources under Sources/" >&2
  exit 1
fi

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

echo "Building app icon…"
ICON_SRC="$ROOT/Assets.xcassets/AppIcon.appiconset"
ICONSET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET"
for name in \
  icon_16x16.png icon_16x16@2x.png \
  icon_32x32.png icon_32x32@2x.png \
  icon_128x128.png icon_128x128@2x.png \
  icon_256x256.png icon_256x256@2x.png \
  icon_512x512.png icon_512x512@2x.png
do
  cp "$ICON_SRC/$name" "$ICONSET/$name"
done
iconutil -c icns "$ICONSET" -o "$APP_NAME.app/Contents/Resources/SonoBar.icns"
rm -rf "$(dirname "$ICONSET")"

PARTIAL="$(mktemp)"
xcrun actool "$ROOT/Assets.xcassets" \
  --compile "$APP_NAME.app/Contents/Resources" \
  --platform macosx \
  --minimum-deployment-target 14.0 \
  --app-icon AppIcon \
  --output-partial-info-plist "$PARTIAL"
rm -f "$PARTIAL"
test -f "$APP_NAME.app/Contents/Resources/SonoBar.icns"
test -f "$APP_NAME.app/Contents/Resources/Assets.car"

echo "Ad-hoc signing…"
codesign --force --sign - \
  --identifier "$BUNDLE_ID" \
  "$APP_NAME.app"
codesign --verify --verbose "$APP_NAME.app"

echo "Built $ROOT/$APP_NAME.app"
