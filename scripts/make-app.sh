#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

swift build -c release

BIN=".build/release/Slime"
APP="build/Slime.app"
MACOS="$APP/Contents/MacOS"
mkdir -p "$MACOS"
cp "$BIN" "$MACOS/Slime"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# Plain clip files. A nested .bundle makes codesign reject the app.
mkdir -p "$APP/Contents/Resources"
rm -rf "$APP/Contents/Resources/Clips" "$APP/Slime_SlimeCore.bundle" "$MACOS/Slime_SlimeCore.bundle"
cp -R Sources/SlimeCore/Clips "$APP/Contents/Resources/Clips"

if [[ -n "${SLIME_SIGN_IDENTITY:-}" ]]; then
  ID="$SLIME_SIGN_IDENTITY"
else
  ID="$(security find-identity -v -p codesigning 2>/dev/null | awk '
    /^[[:space:]]+[0-9]+\)/ && $2 ~ /^[0-9A-Fa-f]{40}$/ { print $2; exit }
  ' || true)"
  if [[ -z "$ID" ]]; then
    ID="-"
    echo "ad-hoc signed: macOS will forget the Accessibility permission on every rebuild"
  fi
fi

codesign --force --sign "$ID" "$APP"

echo "Built and signed: $APP"