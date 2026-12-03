#!/bin/bash
# Build a signed, notarized release package: dist/Notchling.zip
#
#   scripts/release.sh                  build + sign + notarize + package
#   scripts/release.sh --publish        …and create the GitHub release v<version>
#
# Needs full Xcode (universal build), a "Developer ID Application" identity in
# the keychain, and notarization credentials: either a notarytool keychain
# profile, or an App Store Connect API key. Override with:
#   SIGN_IDENTITY="Developer ID Application: …"   NOTARY_PROFILE=…
#   NOTARY_KEY_FILE=AuthKey_XXXX.p8  NOTARY_KEY_ID=XXXX  NOTARY_ISSUER=<uuid>
#
# The package is what get.sh downloads: the app plus the scripts that wire the
# hooks, so users never need Xcode or Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="Notchling"
SIGN_IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)}"
NOTARY_PROFILE="${NOTARY_PROFILE:-voicekey-notary}"
VERSION="$(sed -n 's/.*static let string = "\(.*\)".*/\1/p' Sources/Config.swift)"
DIST="dist"
STAGE="$DIST/$APP_NAME"

[ -n "$SIGN_IDENTITY" ] || { echo "✗ no Developer ID Application identity in the keychain"; exit 1; }
grep -q "<string>$VERSION</string>" Resources/Info.plist || { echo "✗ Info.plist version ≠ $VERSION"; exit 1; }
echo "▸ $APP_NAME $VERSION — $SIGN_IDENTITY"

echo "▸ Building (arm64 + x86_64)…"
swift build -c release --arch arm64 --arch x86_64 2>&1 | grep -E "error:|Build complete" || true
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/$APP_NAME"
[ -x "$BIN" ] || { echo "✗ build failed"; exit 1; }

rm -rf "$DIST"
APP="$STAGE/$APP_NAME.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$STAGE/hooks" "$STAGE/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp hooks/hook.sh "$APP/Contents/Resources/hook.sh"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

echo "▸ Signing…"
codesign --force --options runtime --timestamp -s "$SIGN_IDENTITY" "$APP"
codesign --verify --strict "$APP"

echo "▸ Notarizing (a few minutes)…"
ditto -c -k --keepParent "$APP" "$DIST/notarize.zip"
if [ -n "${NOTARY_KEY_FILE:-}" ]; then
  xcrun notarytool submit "$DIST/notarize.zip" --key "$NOTARY_KEY_FILE" --key-id "$NOTARY_KEY_ID" \
    --issuer "$NOTARY_ISSUER" --wait
else
  xcrun notarytool submit "$DIST/notarize.zip" --keychain-profile "$NOTARY_PROFILE" --wait
fi
xcrun stapler staple "$APP"
spctl --assess --type execute -v "$APP"
rm "$DIST/notarize.zip"

# everything install.sh / uninstall.sh read, next to the app
cp install.sh uninstall.sh LICENSE "$STAGE/"
cp hooks/hook.sh "$STAGE/hooks/"
cp Resources/LaunchAgent.plist "$STAGE/Resources/"
(cd "$DIST" && ditto -c -k --keepParent "$APP_NAME" "$APP_NAME.zip")
rm -rf "$STAGE"
echo "✓ $DIST/$APP_NAME.zip ($(du -h "$DIST/$APP_NAME.zip" | cut -f1))"

if [ "${1:-}" = "--publish" ]; then
  gh release create "v$VERSION" "$DIST/$APP_NAME.zip" --title "Notchling $VERSION" --generate-notes
fi
