#!/bin/bash
# Notchling hook — turns agent events into a per-session state file.
#
#   hook.sh <agent> [event]
#   hook.sh claude --ask       PreToolUse for AskUserQuestion: answer from the notch
#   hook.sh --statusline       Claude Code statusLine: record plan usage, then run
#                              the statusline that was there before us
#
#   <agent>   claude | codex   — which CLI is calling (the installer fills this in)
#   [event]   optional; normally read from the payload's hook_event_name
#
# The agent pipes the event JSON to stdin. We write
#   $NOTCHLING_STATE_DIR/<session_id>.json   (default ~/.config/notchling/sessions)
# and the app aggregates every file in that directory into one display.
#
# Approvals and questions are the one place we block: the hook drops
# <sid>.<rid>.ask next to the state file and waits for the app to write
# <sid>.<rid>.reply. No app, no click within WAIT seconds, or "terminal"
# → print nothing, and the agent asks in the terminal as it always did.
#
# This runs on the agent's critical path — before every tool call — so it is
# written to be cheap: the whole state machine lives in ONE jq invocation
# (jq's startup, ~10 ms, dominates everything else it does here), session id
# and event name are pulled out with bash string ops, and subagent events
# never call jq at all. Always exit 0: a broken indicator must not stop work.

set -u
PATH="$PATH:$HOME/.config/notchling/bin"   # get.sh puts a jq here on macOS 14
AGENT="${1:-claude}"
ARG_EVENT="${2:-}"
DIR="${NOTCHLING_STATE_DIR:-$HOME/.config/notchling/sessions}"
CFG="${DIR%/*}"
WAIT=300                            # seconds to wait for a click before the terminal takes over

payload=$(cat)

# --- statusLine: plan usage --------------------------------------------------
# rate_limits only reaches statusLine commands, never hooks. Keep the newest
# copy for the app, then hand the payload to the user's own statusline.
if [ "$AGENT" = "--statusline" ]; then
  case "$payload" in
    *'"rate_limits"'*)
      printf '%s' "$payload" | jq -c 'select(.rate_limits | type == "object")
        | {five_hour: .rate_limits.five_hour, seven_day: .rate_limits.seven_day,
           updated: (now | floor)}' > "$CFG/usage.json.tmp" 2>/dev/null \
        && [ -s "$CFG/usage.json.tmp" ] && mv -f "$CFG/usage.json.tmp" "$CFG/usage.json"
      rm -f "$CFG/usage.json.tmp" 2>/dev/null ;;
  esac
  prev=$(jq -r '.command // empty' "$CFG/statusline-previous.json" 2>/dev/null)
  [ -n "$prev" ] && printf '%s' "$payload" | /bin/sh -c "$prev"
  exit 0
fi

mkdir -p "$DIR" 2>/dev/null || exit 0
command -v jq >/dev/null 2>&1 || exit 0

# Opt-in event trace: `touch ~/.config/notchling/trace`.
TRACE=""
[ -f "$DIR/../trace" ] && TRACE="$DIR/../trace.log"

# --- session id and event, without paying for a jq start ---------------------
# Both are plain identifiers in practice; anything unexpected falls back to jq.
field() {  # field <key> ; prints the string value of a top-level-ish key
  local key="\"$1\":\"" rest
  case "$payload" in
    *"$key"*) rest=${payload#*"$key"}; printf '%s' "${rest%%\"*}" ;;
  esac
}
sid=$(field session_id)
EVENT=$(field hook_event_name)
case "$sid"   in *[!A-Za-z0-9_.-]*) sid="" ;; esac
case "$EVENT" in *[!A-Za-z]*)       EVENT="" ;; esac
if [ -z "$sid" ] || { [ -z "$EVENT" ] && [ -z "$ARG_EVENT" ]; }; then
  read -r sid EVENT <<<"$(printf '%s' "$payload" |
    jq -r '"\(.session_id // "unknown") \(.hook_event_name // "")"' 2>/dev/null)"
fi
[ -z "$sid" ] && sid="unknown"
[ -z "$EVENT" ] && EVENT="$ARG_EVENT"
f="$DIR/$sid.json"

trace() { [ -n "$TRACE" ] && printf '%s %-8s %-18s prev=%-10s -> %s\n' \
  "$(date +%H:%M:%S)" "$AGENT" "${EVENT:-?}" "${1:-}" "${2:-}" >> "$TRACE"; :; }

# --- approvals from the notch -------------------------------------------------
# ask_notch <kind> : publishes the request, waits for the app's reply and sets
# $decision (allow | always | deny | answer | terminal | "") and $reply_file.
decision=""
ask_notch() {
  local kind="$1" alive="$CFG/app.alive" age
  # App not running (its heartbeat is touched every second) → do not wait at all.
  age=$(( $(date +%s) - $(stat -f %m "$alive" 2>/dev/null || echo 0) ))
  [ "$age" -le 5 ] || return 0
  local rid="$$${RANDOM}"
  ask_file="$DIR/$sid.$rid.ask"            # globals: the EXIT trap outlives this function
  reply_file="$DIR/$sid.$rid.reply"
  trap 'rm -f "$ask_file" "$ask_file.tmp" "$reply_file" 2>/dev/null' EXIT INT TERM
  local known; known=$(jq -r '.project // ""' "$f" 2>/dev/null)
  printf '%s' "$payload" | jq -c --arg id "$rid" --arg kind "$kind" --arg agent "$AGENT" \
    --arg known "$known" --argjson hookpid $$ '
    { id: $id, kind: $kind, agent: $agent, session: (.session_id // ""),
      project: ((.cwd // "") | split("/") | last // "" | if . == "" then $known else . end),
      tool: (.tool_name // ""),
      input: (if (.tool_input | type) == "object" then .tool_input else {} end),
      always: ($agent == "claude" and ((.permission_suggestions // []) | length) > 0),
      created: (now | floor), hookpid: $hookpid }' > "$ask_file.tmp" 2>/dev/null \
    && mv -f "$ask_file.tmp" "$ask_file" || return 0
  local start=$SECONDS
  while [ ! -s "$reply_file" ]; do
    sleep 0.15
    [ -f "$ask_file" ] || return 0                  # withdrawn by the app
    [ $(( SECONDS - start )) -ge "$WAIT" ] && return 0
    if [ $(( (SECONDS - start) % 3 )) -eq 0 ]; then  # app died while we wait?
      age=$(( $(date +%s) - $(stat -f %m "$alive" 2>/dev/null || echo 0) ))
      [ "$age" -le 5 ] || return 0
    fi
  done
  decision=$(jq -r '.decision // ""' "$reply_file" 2>/dev/null)
}

# PreToolUse(AskUserQuestion) — answer the questions from the notch. The plain
# PreToolUse hook runs in parallel and keeps the state file up to date.
if [ "$ARG_EVENT" = "--ask" ]; then
  case "$payload" in *'"AskUserQuestion"'*) ;; *) exit 0 ;; esac
  ask_notch question
  if [ "$decision" = "answer" ]; then
    jq -c --slurpfile r "$reply_file" '{hookSpecificOutput: {hookEventName: "PreToolUse",
        permissionDecision: "allow",
        updatedInput: (.tool_input + {answers: ($r[0].answers // {})})}}' <<<"$payload"
  fi
  exit 0
fi

# --- events that never touch the state machine -------------------------------
case "$EVENT" in
  SessionEnd)
    rm -f "$f" "$DIR/$sid".*.ask 2>/dev/null; rm -rf "$DIR/$sid.agents" 2>/dev/null
    trace "" "(session ended)"
    [ "$AGENT" = "codex" ] && echo '{}'
    exit 0
    ;;
  SubagentStart|SubagentStop)
    # Marker file per subagent: concurrent hooks would race on a counter in the
    # JSON; the filesystem is atomic for free. The app counts the files.
    AG="$DIR/$sid.agents"
    mkdir -p "$AG" 2>/dev/null
    aid=$(field agent_id)
    case "$aid" in ""|*[!A-Za-z0-9_.-]*) aid="anon-$$-${RANDOM}" ;; esac
    if [ "$EVENT" = "SubagentStart" ]; then
      : > "$AG/$aid" 2>/dev/null
    elif [ -e "$AG/$aid" ]; then
      rm -f "$AG/$aid" 2>/dev/null
    else
      # No usable id: retire any one marker so the count still reaches zero.
      one=$(ls -1 "$AG" 2>/dev/null | head -1)
      [ -n "$one" ] && rm -f "$AG/$one" 2>/dev/null
    fi
    touch "$f" 2>/dev/null          # nudge the app's directory watcher
    trace "" "subagents=$(ls -1 "$AG" 2>/dev/null | wc -l | tr -d ' ')"
    [ "$AGENT" = "codex" ] && echo '{}'
    exit 0
    ;;
esac

# --- the agent's pid, resolved once per session -------------------------------
# The app drops a state file whose process is gone. Claude Code exports
# CLAUDE_PID; for anything else walk up the tree — but only on the session's
# first event, since every `ps` costs more than the rest of this script.
apid=$PPID
if [ ! -f "$f" ]; then
  if [ -n "${CLAUDE_PID:-}" ] && [ "$AGENT" = "claude" ]; then
    apid="$CLAUDE_PID"
  else
    p=$PPID
    for _ in 1 2 3 4 5 6; do
      comm=$(ps -o comm= -p "$p" 2>/dev/null | tr '[:upper:]' '[:lower:]')
      case "${comm##*/}" in *codex*|*claude*) apid=$p; break ;; esac
      p=$(ps -o ppid= -p "$p" 2>/dev/null | tr -d ' ')
      { [ -z "$p" ] || [ "$p" -le 1 ]; } && break
    done
  fi
fi

# --- lock ---------------------------------------------------------------------
# Read-decide-write, and the agent fires hooks concurrently: a turn's trailing
# MessageDisplay overlaps that turn's Stop, and parallel tool calls overlap each
# other. Unlocked, the later writer clobbered the earlier one — a finished turn
# came back as "Replying" and stayed. mkdir is atomic, so it is the lock; a hook
# killed mid-write would strand it, hence the 5 s steal.
LOCK="$f.lock"
take_lock() {
  local i=0 lock_age
  set -C                            # noclobber: `: >` becomes an atomic O_EXCL create
  # A refused redirect is reported by the shell itself, so `2>/dev/null` on the
  # command would not catch it — losing the race is normal here, not an error.
  exec 3>&2 2>/dev/null
  while ! : > "$LOCK"; do
    lock_age=$(( $(date +%s) - $(stat -f %m "$LOCK" 2>/dev/null || date +%s) ))
    if [ "$lock_age" -gt 5 ] 2>/dev/null; then rm -f "$LOCK" 2>/dev/null; continue; fi
    i=$(( i + 1 ))
    [ "$i" -gt 50 ] && break        # ~1 s; never make the agent wait on us
    sleep 0.02
  done
  exec 2>&3 3>&-
  set +C
}
take_lock
trap 'rm -f "$LOCK" 2>/dev/null' EXIT INT TERM

[ -n "$TRACE" ] && prev_state=$(jq -r '.state // ""' "$f" 2>/dev/null)

# --- state machine ------------------------------------------------------------
# Emits the new state file, or nothing at all when the event should be ignored.
state_machine() {  # state_machine <jq args for $cur…>
printf '%s' "$payload" | jq -c "$@" \
  --arg event "$EVENT" --arg agent "$AGENT" --argjson apid "$apid" '
  (now | floor) as $now |
  def clip: (. // "") | tostring | gsub("[\n\r\t]+"; " ") | .[0:160];
  . as $in
  | ($cur[0] // {}) as $c
  | ($c.state // "")   as $prev
  | ($c.steps // 0)    as $sp
  | ($c.updated // 0)  as $pup
  | (if ($c.started // 0) > 0 then $c.started else $now end) as $S
  | (.tool_name // "") as $tool
  | ((if (.tool_input | type) == "object" then .tool_input else {} end)
     | (.command // .file_path // .path // .description // .pattern
        // .url // .query // .prompt // "") | clip) as $tin
  | (.notification_type // "") as $ntype
  | (.error_type // "") as $etype
  # Not every event carries these; keep what the session already knew.
  | (if (.cwd // "") != "" then .cwd else ($c.cwd // "") end) as $cwd
  | (if (.transcript_path // "") != "" then .transcript_path
     else ($c.transcript // "") end) as $tr
  | { tool: "", detail: "", started: $S, elapsed: 0, steps: $sp,
      prompt: ($c.prompt // ""), reply: ($c.reply // "") }
  | if   $event == "UserPromptSubmit"  then .state = "working" | .started = $now | .steps = 0
                                          | .prompt = ($in.prompt | clip)
    elif $event == "PreToolUse" and $tool == "AskUserQuestion"
                                       then .state = "question" | .tool = $tool
                                          | .detail = ($in.tool_input.questions[0].question? | clip)
    elif $event == "PreToolUse"        then .state = "tool"    | .tool = $tool | .detail = $tin
                                          | .steps = ($sp + 1)
    elif $event == "PostToolUseFailure" then .state = "failed" | .tool = $tool | .detail = $tin
    elif $event == "PermissionRequest" then .state = "permission" | .tool = $tool | .detail = $tin
    elif $event == "PreCompact"        then .state = "compacting"
    elif $event == "StopFailure"       then .state = "error" | .detail = $etype
    elif $event == "Interrupt"         then .state = "idle"
    elif $event == "Stop"              then .state = "done"
                                          | .elapsed = (if $now > $S then $now - $S else 0 end)
                                          # newlines kept: the app shows a few lines of it
                                          | .reply = ((.reply | tostring) as $old
                                              | ($in.last_assistant_message // "") | tostring
                                              | if . == "" then $old else .[0:600] end)
    # A turn that already ended must not be reopened by a straggler.
    elif ($event == "PostToolUse" or $event == "PermissionDenied" or $event == "PostCompact")
      then (if $prev == "done" or $prev == "idle" then empty else .state = "working" end)
    elif $event == "Notification"
      then (if   $ntype == "permission_prompt" then .state = "permission"
            elif $ntype == "idle_prompt"       then .state = "idle"
            else empty end)
    # Fires repeatedly while text streams: 1 s debounce so we do not hammer the
    # disk, and it never overrides a state that matters more. done/idle are in
    # that list because Claude Code emits a last MessageDisplay around Stop —
    # without the guard it resurrected the finished turn into "Replying".
    elif $event == "MessageDisplay"
      then (if ($prev == "streaming" and ($now - $pup) < 1) then empty
            elif ($prev | test("^(tool|permission|question|compacting|failed|error|done|idle)$")) then empty
            else .state = "streaming" end)
    else empty end
  | . + { updated: $now, agent: $agent, cwd: $cwd, transcript: $tr,
          project: ($cwd | split("/") | last // ""),
          pid: (if ($c.pid // 0) > 0 then $c.pid else $apid end) }
  ' > "$f.tmp" 2>/dev/null
}

if [ -f "$f" ]; then state_machine --slurpfile cur "$f"; else state_machine --argjson cur '[{}]'; fi
rc=$?
# A non-zero exit means the state file itself is unreadable (a half-written
# file from a killed hook, say). Drop it and replay this event from scratch,
# so recovery costs nothing more than the event that noticed.
if [ "$rc" -ne 0 ] && [ -f "$f" ]; then
  rm -f "$f" 2>/dev/null
  state_machine --argjson cur '[{}]'
  rc=$?
  corrupt=1
fi
if [ -s "$f.tmp" ]; then
  mv -f "$f.tmp" "$f" 2>/dev/null
  trace "${prev_state:-}" "$(jq -r '.state // ""' "$f" 2>/dev/null)"
else
  rm -f "$f.tmp" 2>/dev/null
  trace "${prev_state:-}" "(ignored)"
fi
[ "${corrupt:-0}" = 1 ] && trace "" "(state file was corrupt, rebuilt)"

# The state is written; nothing below may hold the lock — the approval wait
# can take minutes and every other hook of this session needs it.
rm -f "$LOCK" 2>/dev/null
trap - EXIT INT TERM

# --- PermissionRequest: let the notch decide ------------------------------------
# AskUserQuestion has its own PreToolUse hook (--ask); ExitPlanMode wants the plan
# read in full, which the terminal does better. Both stay with the terminal.
if [ "$EVENT" = "PermissionRequest" ] && [ "$(jq -r '.approveInNotch // true' "$CFG.json" 2>/dev/null)" != "false" ]; then
  case "$(field tool_name)" in AskUserQuestion|ExitPlanMode) ;; *)
    ask_notch permission
    case "$decision" in
      allow)  out='{decision: {behavior: "allow"}}' ;;
      always) out='{decision: {behavior: "allow", updatedPermissions: (.permission_suggestions // [])}}' ;;
      deny)   out='{decision: {behavior: "deny", message: "Denied from the notch (Notchling)"}}' ;;
      *)      out="" ;;
    esac
    if [ -n "$out" ]; then
      trace "permission" "notch: $decision"
      # Leave "needs approval" now, not when the tool finishes: an approved
      # build would otherwise sit under a raised hand for its whole run.
      case "$decision" in deny) next=working ;; *) next=tool ;; esac
      take_lock
      jq -c --arg s "$next" '.state = $s | .updated = (now | floor)' "$f" > "$f.tmp" 2>/dev/null \
        && [ -s "$f.tmp" ] && mv -f "$f.tmp" "$f"
      rm -f "$f.tmp" "$LOCK" 2>/dev/null
      jq -c "{hookSpecificOutput: ({hookEventName: \"PermissionRequest\"} + $out)}" <<<"$payload"
      exit 0
    fi
    ;;
  esac
fi

# Codex expects JSON on stdout from a hook; an empty object means "no decision".
[ "$AGENT" = "codex" ] && echo '{}'
exit 0
