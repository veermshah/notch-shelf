#!/bin/bash
# One-time setup for GoldenNotch's automatic updates. Run it on your Mac, from the repo folder:
#
#   ./scripts/setup-updates.sh
#
# It makes two things and saves them only as GitHub Actions secrets of veermshah/notch-shelf
# (nothing goes into the repo):
#   1. The update signing key. Every release's update feed is signed with it, and the app checks
#      that signature before installing anything. Its public half becomes the SPARKLE_PUBLIC_KEY
#      repo variable, which each build puts in the app.
#   2. A self-signed code signing certificate, so every build is signed the same way and macOS keeps
#      Accessibility and Screen Recording permissions after an automatic update.
# A copy of the private signing key also goes into your login Keychain as a backup.
#
# Needs the GitHub CLI signed in (brew install gh, then gh auth login) and Swift (xcode-select --install).
set -euo pipefail

REPO="veermshah/notch-shelf"

command -v gh >/dev/null || { echo "Install the GitHub CLI first: brew install gh, then gh auth login"; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "Sign in to GitHub first: gh auth login"; exit 1; }
command -v swift >/dev/null || { echo "Swift is needed: xcode-select --install"; exit 1; }

if gh secret list -R "$REPO" 2>/dev/null | grep -q '^SPARKLE_PRIVATE_KEY'; then
    echo "SPARKLE_PRIVATE_KEY is already set. A new key would stop installed copies from accepting updates."
    read -r -p "Replace it anyway? Type yes to continue: " answer
    [[ "$answer" == "yes" ]] || { echo "Left everything as it was."; exit 0; }
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
chmod 700 "$WORK"

# 1. Ed25519 update signing key (CryptoKit's raw private key is the 32-byte seed Sparkle uses).
cat > "$WORK/keys.swift" <<'SWIFT'
import CryptoKit
import Foundation
let key = Curve25519.Signing.PrivateKey()
print(key.rawRepresentation.base64EncodedString())
print(key.publicKey.rawRepresentation.base64EncodedString())
SWIFT
KEYS="$(swift "$WORK/keys.swift")"
PRIVATE_KEY="$(sed -n 1p <<<"$KEYS")"
PUBLIC_KEY="$(sed -n 2p <<<"$KEYS")"
[[ ${#PUBLIC_KEY} -eq 44 ]] || { echo "Couldn't make the signing key."; exit 1; }

# 2. Self-signed code signing certificate, valid for 10 years.
cat > "$WORK/cert.cnf" <<'CNF'
[req]
distinguished_name=dn
x509_extensions=ext
prompt=no
[dn]
CN=GoldenNotch Self-Signed
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
CNF
P12_PASSWORD="$(openssl rand -base64 24 | tr -d '/+=')"
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$WORK/cert.key" -out "$WORK/cert.crt" -days 3650 -config "$WORK/cert.cnf" 2>/dev/null
openssl pkcs12 -export -inkey "$WORK/cert.key" -in "$WORK/cert.crt" -name "GoldenNotch Self-Signed" \
    -passout "pass:$P12_PASSWORD" -out "$WORK/cert.p12" 2>/dev/null

# Save them as GitHub secrets (read from stdin, so they never show up in your shell history).
printf '%s' "$PRIVATE_KEY" | gh secret set SPARKLE_PRIVATE_KEY -R "$REPO"
base64 -i "$WORK/cert.p12" | tr -d '\n' | gh secret set CODESIGN_P12 -R "$REPO"
printf '%s' "$P12_PASSWORD" | gh secret set CODESIGN_PASSWORD -R "$REPO"
gh variable set SPARKLE_PUBLIC_KEY -R "$REPO" --body "$PUBLIC_KEY"

# Backup of the update key in your login Keychain, in case the secret is ever lost.
security add-generic-password -U -a "GoldenNotch updates" -s "GoldenNotch update signing key" -w "$PRIVATE_KEY" >/dev/null 2>&1 \
    && echo "Backed up the signing key to your Keychain (\"GoldenNotch update signing key\")." \
    || echo "Couldn't back the key up to your Keychain; the GitHub secret is the only copy."

echo ""
echo "Done. Saved SPARKLE_PRIVATE_KEY, CODESIGN_P12 and CODESIGN_PASSWORD as secrets and SPARKLE_PUBLIC_KEY as a variable."
echo "The next release turns on automatic updates."
