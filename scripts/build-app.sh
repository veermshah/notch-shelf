#!/usr/bin/env bash
# Builds "GoldenNotch.app" into ./build from the Swift package.
# Usage: ./scripts/build-app.sh            (builds for this Mac's chip)
#        UNIVERSAL=1 ./scripts/build-app.sh (Apple silicon and Intel, needs full Xcode)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="GoldenNotch"
EXECUTABLE="GoldenNotch"
BUNDLE_ID="com.veermshah.brimstash"
VERSION="${VERSION:-0.9.17}"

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
# Buddy answers questions about GoldenNotch from this.
cp "$ROOT/README.md" "$APP/Contents/Resources/GoldenNotchGuide.md"

# Sparkle (in-app updates) ships as a framework next to the binary; it goes in Contents/Frameworks.
SPARKLE="$( (find "$BIN_DIR" -maxdepth 2 -name Sparkle.framework -type d 2>/dev/null; find .build/artifacts -path '*macos*' -name Sparkle.framework -type d 2>/dev/null) | head -1 || true)"
if [[ -n "$SPARKLE" ]]; then
    mkdir -p "$APP/Contents/Frameworks"
    cp -R "$SPARKLE" "$APP/Contents/Frameworks/"
    install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/$EXECUTABLE" 2>/dev/null || true
else
    echo "warning: Sparkle.framework not found; in-app updates won't work in this build" >&2
fi

# Now Playing for every app (YouTube in a browser, podcasts, ...): the vendored mediaremote-adapter,
# built as MediaRemoteAdapter.framework and run through /usr/bin/perl. If it doesn't build, the app falls
# back to Music and Spotify only.
MRA="$ROOT/Vendor/mediaremote-adapter"
MRA_FW="$APP/Contents/Frameworks/MediaRemoteAdapter.framework"
MRA_ARCHS=(-arch "$(uname -m)")
if [[ "${UNIVERSAL:-0}" == "1" ]]; then MRA_ARCHS=(-arch arm64 -arch x86_64); fi
mkdir -p "$MRA_FW/Versions/A/Resources"
if clang "${MRA_ARCHS[@]}" -mmacosx-version-min=13.0 -fobjc-arc -fvisibility=default -dynamiclib -w \
    -I"$MRA/include" -I"$MRA/src" \
    "$MRA"/src/adapter/*.m "$MRA"/src/private/*.m "$MRA"/src/utility/*.m \
    -framework Foundation -framework AppKit -framework UniformTypeIdentifiers -framework MediaPlayer \
    -install_name "@rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter" \
    -o "$MRA_FW/Versions/A/MediaRemoteAdapter"; then
    cat > "$MRA_FW/Versions/A/Resources/Info.plist" <<FWPLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>MediaRemoteAdapter</string>
    <key>CFBundleIdentifier</key><string>com.vandenbe.MediaRemoteAdapter</string>
    <key>CFBundleName</key><string>MediaRemoteAdapter</string>
    <key>CFBundlePackageType</key><string>FMWK</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>CFBundleVersion</key><string>0.1.0</string>
</dict>
</plist>
FWPLIST
    ln -sfn A "$MRA_FW/Versions/Current"
    ln -sfn Versions/Current/MediaRemoteAdapter "$MRA_FW/MediaRemoteAdapter"
    ln -sfn Versions/Current/Resources "$MRA_FW/Resources"
    cp "$MRA/bin/mediaremote-adapter.pl" "$APP/Contents/Resources/mediaremote-adapter.pl"
    codesign --force --sign - "$MRA_FW"
else
    echo "warning: MediaRemoteAdapter didn't build; Now Playing will only see Music and Spotify" >&2
    rm -rf "$MRA_FW"
fi

# The update feed's public key comes from the SPARKLE_PUBLIC_KEY repo variable. Without it, updates stay off.
# Public half of the update signing key, from the SPARKLE_PUBLIC_KEY repo variable that
# scripts/setup-updates.sh sets (the private half is the SPARKLE_PRIVATE_KEY secret).
SPARKLE_PUBLIC_KEY="${SPARKLE_PUBLIC_KEY:-}"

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
    <string>$VERSION</string>
    <key>SUFeedURL</key>
    <string>https://goldennotch.veermickey.com/appcast.xml</string>
    <key>SUPublicEDKey</key>
    <string>$SPARKLE_PUBLIC_KEY</string>
    <key>SUEnableAutomaticChecks</key>
    <true/>
    <key>SUAutomaticallyUpdate</key>
    <true/>
    <key>SUScheduledCheckInterval</key>
    <integer>10800</integer>
    <key>SUEnableSystemProfiling</key>
    <false/>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSLocationUsageDescription</key>
    <string>GoldenNotch uses your approximate location only to show the local weather.</string>
    <key>NSLocationWhenInUseUsageDescription</key>
    <string>GoldenNotch uses your approximate location only to show the local weather.</string>
    <key>NSMicrophoneUsageDescription</key>
    <string>Buddy listens while you hold Control and Option, so you can ask Claude out loud. It listens without keys only if you turn on hands-free or Always listen.</string>
    <key>NSSpeechRecognitionUsageDescription</key>
    <string>Buddy turns what it hears into text on this Mac. What you ask goes to Claude as text; the sound never leaves this Mac.</string>
    <key>NSAudioCaptureUsageDescription</key>
    <string>To turn one app down, GoldenNotch plays that app's sound back quieter. Nothing is recorded or kept.</string>
    <key>NSCameraUsageDescription</key>
    <string>The Mirror tab shows your camera so you can check how you look. Nothing is recorded.</string>
    <key>NSDesktopFolderUsageDescription</key>
    <string>GoldenNotch shows your recent screenshots, which macOS saves to the Desktop unless you picked another folder. It only looks at screenshots, and nothing leaves your Mac.</string>
    <key>NSRemindersUsageDescription</key>
    <string>If you turn on Use Apple Reminders, GoldenNotch's to-do list reads and edits one Reminders list you pick.</string>
    <key>NSRemindersFullAccessUsageDescription</key>
    <string>If you turn on Use Apple Reminders, GoldenNotch's to-do list reads and edits one Reminders list you pick.</string>
    <key>NSCalendarsUsageDescription</key>
    <string>GoldenNotch shows the rest of today's events in the notch.</string>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>GoldenNotch shows the rest of today's events in the notch.</string>
    <key>NSBluetoothAlwaysUsageDescription</key>
    <string>GoldenNotch lists your paired Bluetooth devices so you can connect them from the notch, and tells you when one connects. Nothing is sent anywhere.</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>GoldenNotch reads what's playing in Music or Spotify and sends play, pause and skip.</string>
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

# Signing. With the CODESIGN_P12 and CODESIGN_PASSWORD secrets, every build is signed with the same
# self-signed certificate, so macOS keeps Accessibility and Screen Recording permissions across
# automatic updates. Without them (local builds), an ad hoc signature, which macOS treats as a new app
# for those permissions each time.
# For local builds, CODESIGN_IDENTITY names a certificate in your own keychain (for example your
# "Apple Development: ..." one), so a rebuilt app keeps its permissions and Keychain access.
IDENTITY="${CODESIGN_IDENTITY:--}"
if [[ -n "${CODESIGN_P12:-}" && -n "${CODESIGN_PASSWORD:-}" ]]; then
    KC="$ROOT/build/signing.keychain-db"
    KCPW="$(uuidgen)"
    rm -f "$KC"
    P12="$(mktemp -t signing).p12"
    if printf '%s' "$CODESIGN_P12" | base64 --decode > "$P12" \
        && security create-keychain -p "$KCPW" "$KC" \
        && security set-keychain-settings -lut 3600 "$KC" \
        && security unlock-keychain -p "$KCPW" "$KC" \
        && security import "$P12" -f pkcs12 -k "$KC" -P "$CODESIGN_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security >/dev/null \
        && security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KCPW" "$KC" >/dev/null; then
        security list-keychains -d user -s "$KC" $(security list-keychains -d user | tr -d '"')
        IDENTITY="GoldenNotch Self-Signed"
    else
        echo "Couldn't load the signing certificate; signing ad hoc instead." >&2
    fi
    rm -f "$P12"
fi
# Hardened runtime: macOS refuses code injected into the app and limits it to the entitlements listed.
HARDENED=(--options runtime --entitlements "$ROOT/scripts/GoldenNotch.entitlements")
if ! codesign --force "${HARDENED[@]}" --sign "$IDENTITY" "$APP"; then
    echo "Signing with $IDENTITY failed; signing ad hoc instead." >&2
    codesign --force "${HARDENED[@]}" --sign - "$APP"
fi
codesign -dv "$APP" 2>&1 | grep -E "Authority|Signature" || true

echo ""
echo "Built: $APP"
echo "Run it with: open \"$APP\""
