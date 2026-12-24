#!/usr/bin/env bash
# Draws the app icon: Resources/AppIcon.svg becomes Resources/AppIcon.png (1024 px, for the app)
# and site/public/icon.png (for the website). Edit the .svg, then run this.
# Needs Chrome or Chromium, because the drawing uses soft shadows that other converters leave out.
set -euo pipefail
cd "$(dirname "$0")/.."

CHROME="${CHROME:-}"
for try in "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" google-chrome chromium /opt/pw-browsers/chromium; do
    [[ -n "$CHROME" ]] && break
    command -v "$try" >/dev/null 2>&1 && CHROME="$try"
done
[[ -n "$CHROME" ]] || { echo "Install Google Chrome, or set CHROME to a Chromium browser." >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
{ echo '<style>*{margin:0;background:transparent}svg{display:block}</style>'; cat Resources/AppIcon.svg; } > "$WORK/icon.html"
"$CHROME" --headless --no-sandbox --disable-gpu --hide-scrollbars --force-device-scale-factor=1 --window-size=1024,1024 \
    --default-background-color=00000000 --screenshot="$WORK/icon.png" "file://$WORK/icon.html" >/dev/null 2>&1
[[ -s "$WORK/icon.png" ]] || { echo "The browser didn't draw anything." >&2; exit 1; }
cp "$WORK/icon.png" Resources/AppIcon.png
cp "$WORK/icon.png" site/public/icon.png
echo "Wrote Resources/AppIcon.png and site/public/icon.png"
