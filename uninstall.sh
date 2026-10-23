#!/bin/bash
# Stop Notchling, remove the app, the LaunchAgent, the hook and its state.
#   ./uninstall.sh          keeps ~/.config/notchling.json
#   ./uninstall.sh --purge  removes the config file too
set -uo pipefail

APP_NAME="Notchling"
LABEL="io.github.senbuilds.notchling"
CFG_DIR="$HOME/.config/notchling"
CLAUDE_SETTINGS="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"
CODEX_HOOKS="${CODEX_HOME:-$HOME/.codex}/hooks.json"
AGENT_PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$AGENT_PLIST"
rm -rf "/Applications/$APP_NAME.app"

strip_hooks() {  # strip_hooks <file>
  [ -s "$1" ] || return 0
  local tmp; tmp=$(mktemp)
  jq '
    if .hooks then
      .hooks |= with_entries(.value |= map(select(
        ((.hooks // []) | any(.command // "" | test("notchling|island/hook\\.sh"))) | not)))
      | .hooks |= with_entries(select(.value | length > 0))
    else . end
  ' "$1" > "$tmp" && mv "$tmp" "$1"
}
strip_hooks "$CLAUDE_SETTINGS"

# Hand the statusline back to whatever we wrapped (or drop it if there was none).
if [ -s "$CLAUDE_SETTINGS" ] && jq -e '.statusLine.command // "" | test("notchling")' "$CLAUDE_SETTINGS" >/dev/null; then
  tmp=$(mktemp)
  if [ -s "$CFG_DIR/statusline-previous.json" ]; then
    jq --slurpfile p "$CFG_DIR/statusline-previous.json" '.statusLine = $p[0]' "$CLAUDE_SETTINGS" > "$tmp"
  else
    jq 'del(.statusLine)' "$CLAUDE_SETTINGS" > "$tmp"
  fi && mv "$tmp" "$CLAUDE_SETTINGS"
fi
strip_hooks "$CODEX_HOOKS"

rm -rf "$CFG_DIR" "$HOME/.claude/island"
[ "${1:-}" = "--purge" ] && rm -f "$HOME/.config/notchling.json"
echo "✓ Notchling removed"
