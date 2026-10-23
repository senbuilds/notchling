#!/bin/bash
# Install the latest Notchling release without Xcode:
#
#   curl -fsSL https://raw.githubusercontent.com/senbuilds/notchling/main/get.sh | bash
#
# Downloads the signed, notarized app from GitHub Releases, then runs the
# packaged install.sh (copies the app, wires the hooks, starts it at login).
# Arguments are passed on:  … | bash -s -- --no-codex
set -euo pipefail

REPO="senbuilds/notchling"
URL="https://github.com/$REPO/releases/latest/download/Notchling.zip"
JQ_URL_BASE="https://github.com/jqlang/jq/releases/download/jq-1.7.1"

major="$(sw_vers -productVersion | cut -d. -f1)"
[ "$major" -ge 14 ] || { echo "✗ Notchling needs macOS 14 or later"; exit 1; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

echo "▸ Downloading Notchling…"
curl -fsSL "$URL" -o "$tmp/Notchling.zip"
ditto -x -k "$tmp/Notchling.zip" "$tmp"

# macOS 15+ ships /usr/bin/jq; on 14 fetch the official static build
if ! command -v jq >/dev/null && [ ! -x "$HOME/.config/notchling/bin/jq" ]; then
  echo "▸ Fetching jq (not included in macOS 14)…"
  case "$(uname -m)" in arm64) jq_bin="jq-macos-arm64" ;; *) jq_bin="jq-macos-amd64" ;; esac
  mkdir -p "$HOME/.config/notchling/bin"
  curl -fsSL "$JQ_URL_BASE/$jq_bin" -o "$HOME/.config/notchling/bin/jq"
  chmod +x "$HOME/.config/notchling/bin/jq"
fi

bash "$tmp/Notchling/install.sh" "$@"
