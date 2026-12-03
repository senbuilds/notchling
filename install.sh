#!/bin/bash
# Build, install and start Notchling, and wire its hook into the agents.
#
#   ./install.sh              build + install; hooks for Claude Code and (if ~/.codex exists) Codex
#   ./install.sh --no-codex   skip Codex
#   ./install.sh --codex      force Codex hooks even if ~/.codex is missing
#
# Safe to re-run: hook entries are replaced, not duplicated.
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Notchling"
LABEL="io.github.senbuilds.notchling"
APP="build/$APP_NAME.app"
CFG_DIR="$HOME/.config/notchling"
HOOK="$CFG_DIR/hook.sh"
CLAUDE_SETTINGS="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"
CODEX_HOOKS="${CODEX_HOME:-$HOME/.codex}/hooks.json"
AGENT_PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

WITH_CODEX=auto
for a in "$@"; do
  case "$a" in
    --codex)    WITH_CODEX=yes ;;
    --no-codex) WITH_CODEX=no ;;
    *) echo "unknown option: $a" >&2; exit 2 ;;
  esac
done

# get.sh drops a jq here on macOS 14, which doesn't ship one
export PATH="$PATH:$HOME/.config/notchling/bin"
command -v jq >/dev/null || { echo "✗ jq is required (brew install jq)"; exit 1; }

if [ -d "$APP_NAME.app" ]; then
  # Release package: the app next to this script is already signed and notarized.
  APP="$APP_NAME.app"
  echo "▸ Using the prebuilt $APP"
else
  command -v swift >/dev/null || { echo "✗ Swift toolchain missing (xcode-select --install)"; exit 1; }
  echo "▸ Building…"
  swift build -c release 2>&1 | grep -E "error:|Build complete" || true
  BIN="$(swift build -c release --show-bin-path)/$APP_NAME"
  [ -x "$BIN" ] || { echo "✗ build failed"; exit 1; }

  rm -rf "$APP"
  mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
  cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
  cp Resources/Info.plist "$APP/Contents/Info.plist"
  cp hooks/hook.sh "$APP/Contents/Resources/hook.sh"
  cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
  codesign --force -s - "$APP"
fi

echo "▸ Installing to /Applications…"
rm -rf "/Applications/$APP_NAME.app"
cp -R "$APP" /Applications/

# ------------------------------------- migrate from the pre-rename Claude Island
LEGACY_LABEL="tech.layerlab.claude-island"
LEGACY_CFG_DIR="$HOME/.config/claude-island"
if [ -e "$HOME/Library/LaunchAgents/$LEGACY_LABEL.plist" ] || [ -d /Applications/ClaudeIsland.app ]; then
  launchctl bootout "gui/$(id -u)/$LEGACY_LABEL" 2>/dev/null || true
  rm -f "$HOME/Library/LaunchAgents/$LEGACY_LABEL.plist"
  rm -rf /Applications/ClaudeIsland.app
  echo "▸ Replaced the old ClaudeIsland app"
fi
if [ -f "$HOME/.config/claude-island.json" ] && [ ! -f "$HOME/.config/notchling.json" ]; then
  cp "$HOME/.config/claude-island.json" "$HOME/.config/notchling.json"
  echo "▸ Settings carried over to ~/.config/notchling.json"
fi

echo "▸ Hook → $HOOK"
mkdir -p "$CFG_DIR/sessions"
install -m 755 hooks/hook.sh "$HOOK"

# ---------------------------------------------------------------- Claude Code
# Drop any earlier Notchling entries (old path or new), then add ours.
merge_hooks() {  # merge_hooks <file> <root-key-path> <agent> <events...>
  local file="$1" root="$2" agent="$3"; shift 3
  local events; events=$(printf '%s\n' "$@" | jq -R . | jq -s .)
  mkdir -p "$(dirname "$file")"
  [ -s "$file" ] || echo '{}' > "$file"
  local tmp; tmp=$(mktemp)
  jq --arg cmd "$HOOK $agent" --argjson events "$events" --arg root "$root" '
    def clean: with_entries(.value |= map(select(
        ((.hooks // []) | any(.command // "" | test("notchling|island/hook\\.sh"))) | not)));
    def add_ours: reduce $events[] as $e (.;
        .[$e] = ((.[$e] // []) + [{hooks: [{type: "command", command: $cmd}]}]));
    .[$root] = ((.[$root] // {}) | clean | add_ours)
  ' "$file" > "$tmp" && mv "$tmp" "$file"
}

merge_hooks "$CLAUDE_SETTINGS" hooks claude \
  UserPromptSubmit PreToolUse PostToolUse PostToolUseFailure PermissionRequest PermissionDenied \
  Notification MessageDisplay PreCompact PostCompact SubagentStart SubagentStop \
  StopFailure Stop SessionEnd
# Approvals wait for a click in the notch (up to 5 min, then the terminal asks),
# so those entries need a timeout above that. AskUserQuestion gets its own
# blocking PreToolUse entry; the plain one keeps tracking state in parallel.
tmp=$(mktemp)
jq --arg cmd "$HOOK claude --ask" '
  .hooks.PermissionRequest |= map(if ((.hooks // []) | any(.command // "" | test("notchling")))
                                  then .hooks |= map(. + {timeout: 330}) else . end)
  | .hooks.PreToolUse += [{matcher: "AskUserQuestion",
                           hooks: [{type: "command", command: $cmd, timeout: 330}]}]
' "$CLAUDE_SETTINGS" > "$tmp" && mv "$tmp" "$CLAUDE_SETTINGS"
echo "▸ Claude Code hooks → $CLAUDE_SETTINGS"

# Plan usage only reaches statusLine commands. Wrap whatever statusline is
# configured: ours records rate_limits, then runs the previous one unchanged.
SL_PREV="$CFG_DIR/statusline-previous.json"
case "$(jq -r '.statusLine.command // ""' "$CLAUDE_SETTINGS")" in
  *notchling*) ;;                                       # already wrapped
  *claude-island/hook.sh*)                              # wrapped by the pre-rename build
    old="$LEGACY_CFG_DIR/statusline-previous.json"
    if [ -s "$old" ]; then cp "$old" "$SL_PREV"; else rm -f "$SL_PREV"; fi ;;
  *NotchBuddy/nb-hook*)                                 # Coucou wraps the real one
    nb="$HOME/Library/Application Support/NotchBuddy/statusline-previous.json"
    if [ -s "$nb" ]; then cp "$nb" "$SL_PREV"; else rm -f "$SL_PREV"; fi ;;
  "") rm -f "$SL_PREV" ;;
  *) jq '.statusLine' "$CLAUDE_SETTINGS" > "$SL_PREV" ;;
esac
tmp=$(mktemp)
jq --arg cmd "$HOOK --statusline" \
  '.statusLine = ((.statusLine // {padding: 0}) + {type: "command", command: $cmd})' \
  "$CLAUDE_SETTINGS" > "$tmp" && mv "$tmp" "$CLAUDE_SETTINGS"
echo "▸ Statusline → plan usage (previous statusline kept: ${SL_PREV/#$HOME/~})"

# ---------------------------------------------------------------------- Codex
if [ "$WITH_CODEX" = yes ] || { [ "$WITH_CODEX" = auto ] && [ -d "$(dirname "$CODEX_HOOKS")" ]; }; then
  merge_hooks "$CODEX_HOOKS" hooks codex \
    UserPromptSubmit PreToolUse PostToolUse PermissionRequest PreCompact PostCompact \
    SubagentStart SubagentStop Stop Interrupt SessionEnd
  # Codex caps Interrupt hooks at 1–3 s; say so explicitly. Approvals wait for the notch.
  tmp=$(mktemp)
  jq '.hooks.Interrupt |= map(.hooks |= map(if (.command | test("notchling")) then . + {timeout: 1} else . end))
      | .hooks.PermissionRequest |= map(.hooks |= map(if (.command | test("notchling")) then . + {timeout: 330} else . end))' \
    "$CODEX_HOOKS" > "$tmp" && mv "$tmp" "$CODEX_HOOKS"
  echo "▸ Codex hooks → $CODEX_HOOKS"
  echo "  ⚠ Codex only runs hooks it trusts: open Codex and run /hooks once to approve."
fi

# ------------------------------------------------------- migrate the old layout
if [ -d "$HOME/.claude/island" ]; then
  rm -rf "$HOME/.claude/island"
  echo "▸ Removed legacy ~/.claude/island (state now lives in $CFG_DIR)"
fi

# ---------------------------------------------------------------- LaunchAgent
mkdir -p "$(dirname "$AGENT_PLIST")"
sed "s#__PROGRAM__#/Applications/$APP_NAME.app/Contents/MacOS/$APP_NAME#" \
  Resources/LaunchAgent.plist > "$AGENT_PLIST"

echo "▸ Starting…"
UID_="$(id -u)"
# launchd pins the service to the code signature it first saw. An ad-hoc
# signature changes with every build, so a kickstart of the replaced binary
# gets SIGKILLed ("Code Signature Invalid") until launchd gives up. Fully
# re-register the service instead: bootout forgets the old identity.
launchctl bootout "gui/$UID_/$LABEL" 2>/dev/null || true
sleep 1
launchctl bootstrap "gui/$UID_" "$AGENT_PLIST"

for _ in $(seq 15); do
  if pgrep -x "$APP_NAME" >/dev/null; then
    echo "✓ Running (pid $(pgrep -x "$APP_NAME" | head -1))"
    exit 0
  fi
  sleep 1
done
echo "✗ Did not start. Logs: log show --last 2m --predicate 'process == \"$APP_NAME\"'"
exit 1
