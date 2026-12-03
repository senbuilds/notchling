#!/bin/bash
# Local dev install: release build, Developer ID signature (keeps the Screen
# Recording grant across rebuilds), replace /Applications, restart the agent.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release 2>&1 | grep -E "error|Build complete"
BIN="$(swift build -c release --show-bin-path)/Notchling"; APP=build/Notchling.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Notchling"; cp Resources/Info.plist "$APP/Contents/Info.plist"; cp hooks/hook.sh "$APP/Contents/Resources/hook.sh"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
ID="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)"
codesign --force --options runtime -s "$ID" "$APP" 2>/dev/null
L=io.github.senbuilds.notchling
launchctl bootout "gui/$(id -u)/$L" 2>/dev/null || true; sleep 1
rm -rf /Applications/Notchling.app && cp -R "$APP" /Applications/
for i in 1 2 3; do launchctl bootstrap "gui/$(id -u)" "$HOME/Library/LaunchAgents/$L.plist" 2>/dev/null && break; sleep 1; done
sleep 1; pgrep -fl Notchling
