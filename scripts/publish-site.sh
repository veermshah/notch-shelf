#!/usr/bin/env bash
# Run by the Release workflow after the .dmg is built: renders fresh screenshots, puts the .dmg
# and the new version on the website, writes the in-app update feed (when the signing key secret
# exists), and pushes the site change to main so Vercel deploys it.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
: "${VERSION:?VERSION is required}"
DMG="build/Brimstash-$VERSION.dmg"
SITE_URL="https://brimstash.veermickey.com"

# Work on top of the latest main, keeping the build folder (it's untracked).
git fetch --depth=1 origin main
git checkout -B main origin/main

# 1. Screenshots: render the views, compose them on a desktop, crop for the site.
mkdir -p build/shots build/composed
( build/Brimstash.app/Contents/MacOS/Brimstash --render-snapshots "$ROOT/build/shots" & pid=$!
  for i in $(seq 1 180); do kill -0 $pid 2>/dev/null || break; sleep 1; done
  kill $pid 2>/dev/null || true; wait $pid || true )
python3 -m venv build/venv
build/venv/bin/pip install --quiet pillow
( cd build && venv/bin/python "$ROOT/scripts/compose-snapshots.py" shots composed )
build/venv/bin/python scripts/site-screens.py build/composed site/public/screens

# 2. The download and the version shown on the site.
rm -f site/public/Brimstash-*.dmg
cp "$DMG" site/public/
sed -i '' -E "s/^export const VERSION = \"[^\"]*\";/export const VERSION = \"$VERSION\";/" site/app/brand.ts

# 3. The update feed, signed with the key Veer stores as the SPARKLE_PRIVATE_KEY secret.
if [[ -n "${SPARKLE_PRIVATE_KEY:-}" ]]; then
    SIGN="$(find .build/artifacts -name sign_update -type f | head -1 || true)"
    if [[ -z "$SIGN" ]]; then
        echo "sign_update not found; skipping the update feed" >&2
    else
        KEYFILE="$(mktemp)"
        chmod 600 "$KEYFILE"
        printf '%s' "$SPARKLE_PRIVATE_KEY" > "$KEYFILE"
        ATTRS="$("$SIGN" --ed-key-file "$KEYFILE" "$DMG")"
        rm -f "$KEYFILE"
        DATE="$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')"
        cat > site/public/appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Brimstash</title>
    <link>$SITE_URL/appcast.xml</link>
    <item>
      <title>Brimstash $VERSION</title>
      <pubDate>$DATE</pubDate>
      <sparkle:version>$VERSION</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>13.0</sparkle:minimumSystemVersion>
      <enclosure url="$SITE_URL/Brimstash-$VERSION.dmg" type="application/octet-stream" $ATTRS />
    </item>
  </channel>
</rss>
XML
    fi
else
    echo "No SPARKLE_PRIVATE_KEY secret, so no update feed this time." >&2
fi

# 4. Publish.
git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git add -A site/public site/app/brand.ts
git commit -m "Site: Brimstash $VERSION download and screenshots [skip ci]"
git push origin main
