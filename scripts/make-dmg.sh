#!/usr/bin/env bash
# Wraps build/GoldenNotch.app in a disk image with a shortcut to /Applications,
# so installing is: open the .dmg, drag the app onto Applications.
# Usage: ./scripts/make-dmg.sh   (run ./scripts/build-app.sh first)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="GoldenNotch"
VERSION="${VERSION:-0.9.14}"
APP="$ROOT/build/$APP_NAME.app"
DMG="$ROOT/build/GoldenNotch-$VERSION.dmg"

if [[ ! -d "$APP" ]]; then
    echo "Missing $APP. Run ./scripts/build-app.sh first." >&2
    exit 1
fi

STAGING="$(mktemp -d)"
cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"
cat > "$STAGING/First open, read me.txt" <<TXT
Installing $APP_NAME

1. Drag $APP_NAME onto the Applications folder.
2. Open it from Applications. This build isn't signed by Apple yet, so the first time
   macOS says it can't check it for malware.
3. Open System Settings, Privacy & Security, scroll down, and click "Open Anyway"
   next to $APP_NAME. Then open it again and confirm.
   (Or in Terminal: xattr -dr com.apple.quarantine "/Applications/$APP_NAME.app")

After that it opens normally. Look for the tray icon in your menu bar and the
welcome tour.
TXT

rm -f "$DMG"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGING" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGING"
echo "Built: $DMG"
