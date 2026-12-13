#!/usr/bin/env bash
# Builds a copy a friend can open without a developer key.
# Leaves build/Slime.app signed the way this Mac already trusts it.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

ensure_share_cert() {
  local name="$1"
  local keychain="$HOME/Library/Keychains/login.keychain-db"
  if security find-certificate -c "$name" "$keychain" >/dev/null 2>&1; then
    return
  fi
  local tmp
  tmp="$(mktemp -d)"
  cat > "$tmp/cert.cnf" << EOF
[req]
distinguished_name = dn
x509_extensions = v3
prompt = no
[dn]
CN = $name
[v3]
keyUsage = digitalSignature
extendedKeyUsage = codeSigning
basicConstraints = CA:FALSE
EOF
  openssl req -x509 -newkey rsa:2048 \
    -keyout "$tmp/key.pem" -out "$tmp/cert.pem" \
    -days 3650 -nodes -config "$tmp/cert.cnf" >/dev/null 2>&1
  openssl pkcs12 -export -legacy -out "$tmp/cert.p12" \
    -inkey "$tmp/key.pem" -in "$tmp/cert.pem" -passout pass:slime >/dev/null 2>&1
  security import "$tmp/cert.p12" -k "$keychain" -P slime -A \
    -T /usr/bin/codesign -T /usr/bin/security >/dev/null
  rm -rf "$tmp"
}

"$ROOT/scripts/make-app.sh"

STAGE="$ROOT/build/share/Slime"
ZIP="$ROOT/build/share/Slime.zip"
rm -rf "$STAGE" "$ZIP"
mkdir -p "$STAGE"
# --norsrc drops the AppleDouble files a normal copy would pack into the zip.
# Those files are what make another Mac say the app is damaged.
ditto --norsrc "$ROOT/build/Slime.app" "$STAGE/Slime.app"
rm -rf "$STAGE/Slime.app/Contents/Resources/Slime_SlimeCore.bundle"

# A plain ad-hoc signature makes macOS ask for Accessibility on every
# launch. This local certificate is not an Apple developer key. The same
# one is reused, so a friend's allow sticks for this copy.
SHARE_CERT="Slime Local"
ensure_share_cert "$SHARE_CERT"
codesign --remove-signature "$STAGE/Slime.app"
codesign --force --sign "$SHARE_CERT" \
  --identifier "dev.slime.Slime" \
  -r="designated => identifier \"dev.slime.Slime\" and certificate leaf[subject.CN] = \"$SHARE_CERT\"" \
  "$STAGE/Slime.app"
codesign --verify --strict "$STAGE/Slime.app"

cat > "$STAGE/Open Slime.command" << 'EOF'
#!/bin/bash
cd "$(dirname "$0")"
if [[ ! -d "Slime.app" ]]; then
  echo "Keep this file next to Slime.app."
  exit 1
fi
# AirDrop, Mail, and browsers mark the app as a download. Only that mark
# is cleared. Wiping every attribute would break the signature, and then
# macOS would ask for permission on every launch.
xattr -dr com.apple.quarantine "Slime.app"
open "Slime.app"
EOF
chmod +x "$STAGE/Open Slime.command"

cat > "$STAGE/Read me.txt" << 'EOF'
How to open Slime

The newest macOS will say Slime is damaged and only offer the Trash. He is not damaged. Apple removed the button that used to allow an app it has not checked.

1. Open Terminal.
2. Paste this, then press the space bar. Do not press Return yet.

xattr -dr com.apple.quarantine 

3. Drag Slime.app onto the Terminal window and press Return.
4. Open Slime. macOS then asks you to allow him in Accessibility. He stays hidden until you allow it, and he does not ask again.

Needs an Apple silicon Mac with macOS 15 or newer.
EOF

ditto -c -k --norsrc --keepParent "$STAGE" "$ZIP"

echo "Share this file: $ZIP"
echo "build/Slime.app stays signed for this Mac."
