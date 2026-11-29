#!/usr/bin/env bash
# Builds "Notch Shelf.app" into ./build from the Swift package.
# Usage: ./scripts/build-app.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="Notch Shelf"
EXECUTABLE="NotchShelf"
BUNDLE_ID="com.veermshah.notchshelf"
VERSION="0.2.0"

echo "Building $EXECUTABLE (release)..."
swift build -c release --product "$EXECUTABLE"
BIN_DIR="$(swift build -c release --show-bin-path)"

APP="$ROOT/build/$APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$EXECUTABLE" "$APP/Contents/MacOS/$EXECUTABLE"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>$EXECUTABLE</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSLocationUsageDescription</key>
    <string>Notch Shelf uses your approximate location only to show the local weather.</string>
    <key>NSLocationWhenInUseUsageDescription</key>
    <string>Notch Shelf uses your approximate location only to show the local weather.</string>
    <key>NSMicrophoneUsageDescription</key>
    <string>Buddy listens only while you hold Control-Option-Space, so you can ask Claude a question out loud.</string>
    <key>NSSpeechRecognitionUsageDescription</key>
    <string>Buddy turns your spoken question into text on this Mac before sending it to Claude.</string>
    <key>NSCameraUsageDescription</key>
    <string>The Mirror tab shows your camera so you can check how you look. Nothing is recorded.</string>
    <key>NSCalendarsUsageDescription</key>
    <string>Notch Shelf shows the rest of today's events in the notch.</string>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>Notch Shelf shows the rest of today's events in the notch.</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>Notch Shelf reads what's playing in Music or Spotify and sends play, pause and skip.</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Any file</string>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>LSHandlerRank</key>
            <string>None</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.item</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
PLIST

# Ad hoc signature so macOS runs it locally and can remember the location permission.
codesign --force --sign - "$APP"

echo ""
echo "Built: $APP"
echo "Run it with: open \"$APP\""
