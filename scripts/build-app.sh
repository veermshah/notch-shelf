#!/usr/bin/env bash
# Builds "Brimstash.app" into ./build from the Swift package.
# Usage: ./scripts/build-app.sh            (builds for this Mac's chip)
#        UNIVERSAL=1 ./scripts/build-app.sh (Apple silicon and Intel, needs full Xcode)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="Brimstash"
EXECUTABLE="Brimstash"
BUNDLE_ID="com.veermshah.brimstash"
VERSION="${VERSION:-0.5.1}"

ARCH_FLAGS=()
if [[ "${UNIVERSAL:-0}" == "1" ]]; then
    ARCH_FLAGS=(--arch arm64 --arch x86_64)
fi

echo "Building $EXECUTABLE (release)..."
swift build -c release --product "$EXECUTABLE" "${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}"
BIN_DIR="$(swift build -c release --show-bin-path "${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}")"

APP="$ROOT/build/$APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/$EXECUTABLE" "$APP/Contents/MacOS/$EXECUTABLE"

# App icon: Resources/AppIcon.png (1024 px) turned into an .icns.
if [[ -f "$ROOT/Resources/AppIcon.png" ]]; then
    ICONSET="$(mktemp -d)/AppIcon.iconset"
    mkdir -p "$ICONSET"
    for size in 16 32 128 256 512; do
        sips -z $size $size "$ROOT/Resources/AppIcon.png" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
        double=$((size * 2))
        sips -z $double $double "$ROOT/Resources/AppIcon.png" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>$EXECUTABLE</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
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
    <string>Brimstash uses your approximate location only to show the local weather.</string>
    <key>NSLocationWhenInUseUsageDescription</key>
    <string>Brimstash uses your approximate location only to show the local weather.</string>
    <key>NSMicrophoneUsageDescription</key>
    <string>Buddy listens only while you hold Control-Option-Space, so you can ask Claude a question out loud.</string>
    <key>NSSpeechRecognitionUsageDescription</key>
    <string>Buddy turns your spoken question into text on this Mac before sending it to Claude.</string>
    <key>NSCameraUsageDescription</key>
    <string>The Mirror tab shows your camera so you can check how you look. Nothing is recorded.</string>
    <key>NSCalendarsUsageDescription</key>
    <string>Brimstash shows the rest of today's events in the notch.</string>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>Brimstash shows the rest of today's events in the notch.</string>
    <key>NSBluetoothAlwaysUsageDescription</key>
    <string>Brimstash lists your paired Bluetooth devices so you can connect them from the notch, and tells you when one connects. Nothing is sent anywhere.</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>Brimstash reads what's playing in Music or Spotify and sends play, pause and skip.</string>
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
