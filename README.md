<div align="center">

<img src="docs/media/logo.svg" width="112" alt="Notchling">

# Notchling

A notch status indicator for Claude Code and Codex on macOS.

[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?style=flat-square&logo=apple&logoColor=white)](#install)
[![Universal](https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-000000?style=flat-square)](#install)
[![Notarized](https://img.shields.io/badge/notarized-by%20Apple-000000?style=flat-square)](#install)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?style=flat-square&logo=swift&logoColor=white)](Package.swift)
[![Claude Code](https://img.shields.io/badge/Claude%20Code-supported-D97757?style=flat-square)](#install)
[![Codex](https://img.shields.io/badge/Codex%20CLI-supported-10A37F?style=flat-square)](#install)
[![License: MIT](https://img.shields.io/badge/license-MIT-30D158?style=flat-square)](LICENSE)

**English** · [简体中文](README.zh.md)

<br>

<img src="docs/media/hero.gif" width="780" alt="The notch grows into a capsule while Claude Code works, opens a card for an approval, and lists every session on hover">

</div>

<br>

I usually have a few Claude Code and Codex sessions running at once, each in its own terminal. They work for a few minutes and then stop to ask for a permission, or they finish, and I find out ten minutes later when I happen to switch back.

Notchling shows their status in the MacBook notch. While an agent works, the notch grows a little: an icon for what it's doing on the left, a timer on the right. When it needs you or finishes, it plays a short chime. A permission request opens a card in the notch, and you can allow or deny it without leaving the window you're in.

## What it does

- Shows the current step of the agent: thinking, reading, editing, running a command, browsing, running subagents, compacting context, replying. Each has its own icon and color.
- Lets you answer permission prompts from the notch (*Deny*, *Always allow*, *Allow*, or *In terminal* to answer the usual way). `AskUserQuestion` works too, including multi-select and several questions in a row.
- When you hover over the notch, lists every session with its project, state, and the command it's running or the last thing it said. Click a session to bring its terminal to the front.
- Shows plan usage at the bottom of that card: Claude's 5-hour and weekly limits, Codex's rate limits, and when each one resets.
- Plays a sound only for two things: an agent needs you, or an agent is done.
- Uses about 0.1% CPU when idle. The hook adds roughly 20 ms per agent event.
- Has no account, no analytics and no network code of its own. All state is in `~/.config/notchling`.

## Screenshots

<table>
<tr>
<td width="50%" valign="top">
<img src="docs/media/states.gif" alt="Every state the compact capsule can show"><br>
All the states, using SF Symbols and the system's own symbol animations.
</td>
<td width="50%" valign="top">
<img src="docs/media/approve.gif" alt="Approving and denying two agents' requests from the notch"><br>
Two agents asking at the same time. The second one waits until you've answered the first.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<img src="docs/media/question.gif" alt="Answering an AskUserQuestion with single and multi-select options"><br>
Answering an <code>AskUserQuestion</code>: one single-choice question, then one multi-select.
</td>
<td width="50%" valign="top">
<img src="docs/media/sessions.gif" alt="Hovering the notch to see every session and plan usage"><br>
Hovering over the notch shows all sessions and plan usage.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<img src="docs/media/ambient.gif" alt="Aurora mode: colored light spilling from the notch"><br>
Aurora mode, off by default. The state color glows below the notch.
</td>
<td width="50%" valign="top">
<img src="docs/media/pill.gif" alt="A small pill on an external display without a notch"><br>
On a display without a notch, it shows as a small pill in the menu bar.
</td>
</tr>
</table>

## Install

You need macOS 14 or later (a notch is optional) and [Claude Code](https://docs.claude.com/en/docs/claude-code), [Codex CLI](https://github.com/openai/codex) 0.152+, or both. Paste this into Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/senbuilds/notchling/main/get.sh | bash
```

This downloads the latest release from GitHub. The app is signed and notarized by Apple, so macOS opens it without warnings, and you don't need Xcode or anything else. On macOS 14 it also fetches `jq`, which newer macOS versions include.

<details>
<summary>Build from source instead</summary>

This needs Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/senbuilds/notchling.git
cd notchling
./install.sh
```
</details>

The installer copies the app to `/Applications`, adds a LaunchAgent so it starts at login, and registers the hooks:

| Agent | File | Notes |
|---|---|---|
| Claude Code | `~/.claude/settings.json` | Takes effect immediately. If you already have a statusline, it keeps working; Notchling only reads the usage numbers it receives. |
| Codex | `~/.codex/hooks.json` | Only if `~/.codex` exists. Codex runs hooks only after you trust them: run `/hooks` in Codex once and approve the entry. |

To update, run the same command again (or `git pull && ./install.sh` if you built from source). It replaces its own hook entries and never adds duplicates. To leave Codex alone, add `--no-codex`: `… | bash -s -- --no-codex`.

To remove it, run `uninstall.sh` from the source folder, or this:

```sh
curl -fsSL https://raw.githubusercontent.com/senbuilds/notchling/main/uninstall.sh | bash
```

It also puts your old statusline back. Add `--purge` to delete the settings file as well.

## States

| State | Icon | When |
|---|---|---|
| Thinking | sparkles, purple | between tool calls, before any text |
| Reading / Searching | waveform, blue | `Read`, `Grep`, `Glob`, `list_dir` … |
| Editing | waveform, orange | `Edit`, `Write`, `apply_patch` … |
| Running | waveform, teal | `Bash`, `shell`, `exec_command` … |
| Browsing | waveform, indigo | `WebFetch`, `WebSearch` |
| Delegating | waveform, pink | subagents (`Task`, `spawn_agent`) |
| Compacting | circular arrows | context compaction |
| Replying | ellipsis | text is streaming |
| **Needs approval** | raised hand | permission prompt (chime, card opens) |
| **Has a question** | question bubble | `AskUserQuestion` (chime, card opens) |
| Tool failed / Error | red triangle | tool error, rate limit, auth or billing error |
| **Done** | green checkmark | turn finished (chime, then fades out) |

If several sessions are active, the notch shows the most urgent one, in this order: approval, error, tool, replying, thinking, done.

## Configuration

Settings live in `~/.config/notchling.json`. All keys are optional, and changes apply when you save the file.

```jsonc
{
  "language": "auto",        // "auto" | "en" | "zh"
  "theme": "system",         // "system" (Apple's dark palette) | "catppuccin"
  "ambient": false,          // aurora glow under the capsule
  "hoverExpand": true,       // show the sessions card on hover
  "approveInNotch": true,    // answer permission prompts and questions in the card
  "showUsage": true,         // plan usage at the bottom of the card
  "screens": "all",          // "all" (pill on screens without a notch) | "notch" | "main"
  "soundEnabled": true,
  "soundVolume": 0.5,

  // Apple doesn't publish the notch size, so these are tuned by eye
  "heightPadding": 0,        // extra height beyond the notch (pt)
  "widthPadding": 0,         // extra width beyond the notch (pt)
  "padOuter": 5,             // icon/timer to capsule edge
  "padInner": 2,             // icon/timer to notch edge
  "plateColor": "#000000"    // set to "#BBBBBB" while tuning to see the real notch
}
```

To hear the two chimes: `/Applications/Notchling.app/Contents/MacOS/Notchling --test-sound`

## How it works

```
Claude Code ─┐   hook event JSON                       one file per session
             ├──────────────────▶  hook.sh  ─────────▶  ~/.config/notchling/sessions/<id>.json
Codex ───────┘                       ▲  │                              │ watched
                                     │  │ <id>.ask                     ▼
                           <id>.reply│  └──────────────────────▶  Notchling.app  (AppKit + Core Animation)
                                     └──────── your click ───────────────┘
```

The agents call `hooks/hook.sh` on every event. It reads the event JSON, runs `jq` once, and rewrites a small state file for that session. Writes are locked, because Claude Code sometimes fires two events in the same instant. The script always exits 0, so if something goes wrong in Notchling, the agent keeps working.

Permission requests are the one case where the hook waits. It writes an `.ask` file and polls for the `.reply` that the app writes when you click. If you pick *In terminal*, don't answer within 5 minutes, or the app isn't running, the hook returns nothing and the agent asks in the terminal as usual.

The app watches the sessions directory, forgets sessions whose process has exited, and treats the transcript's modification time as a heartbeat. The capsule is a `CAShapeLayer` with continuous-curvature corners, animated with a spring. Plan usage comes from the payload Claude Code sends to statusline commands (the hook passes it on to your own statusline unchanged) and from `codex app-server`.

## FAQ

<details>
<summary><b>Does the hook slow the agent down?</b></summary>

A little. Each event costs about 20 ms, mostly `jq` starting up, and a typical turn has about 25 events, so roughly half a second per turn. Subagent events don't run `jq` at all.
</details>

<details>
<summary><b>What about Macs without a notch, or external displays?</b></summary>

With the default `"screens": "all"`, every display gets an indicator. Displays without a notch show a small pill in the middle of the menu bar.
</details>

<details>
<summary><b>The capsule doesn't line up with the notch.</b></summary>

Set `"plateColor": "#BBBBBB"` so you can see the real notch behind it, adjust `heightPadding` and `widthPadding` until the edges match, then set the color back to black.
</details>

<details>
<summary><b>Nothing happens with Codex.</b></summary>

Codex only runs hooks you have trusted. Run `/hooks` in Codex and approve the Notchling entry. You need to do this again after each update, because the hook file changes.
</details>

<details>
<summary><b>I answered in the terminal and the card stayed open.</b></summary>

It should close within a second or two. Claude Code doesn't send a hook event when you reject a prompt with <kbd>Esc</kbd>, so Notchling watches the transcript instead: once it's written to again, the prompt has been handled.
</details>

<details>
<summary><b>Nothing shows up at all.</b></summary>

Check whether it's running with `pgrep -x Notchling`. If it isn't, look at `log show --last 2m --predicate 'process == "Notchling"'`. After a rebuild, restart it with `./install.sh`, not `pkill`, because the LaunchAgent would just start the old binary again.
</details>

## Development

```sh
swift build          # Swift 6 with strict concurrency; Command Line Tools are enough
./install.sh         # build, install, restart
CLAUDE_CONFIG_DIR=/tmp/cc ./install.sh   # try it against a throwaway Claude config
scripts/release.sh --publish             # signed + notarized universal build → GitHub release (needs Xcode)
```

The GIFs in this README aren't screen recordings. [`docs/demo`](docs/demo) has an HTML copy of the UI that uses the same shapes, spring constants and colors as the Swift code. It runs on a virtual clock and is captured frame by frame:

```sh
swift docs/demo/export-symbols.swift     # export SF Symbols to local PNGs (not committed)
npm i -g playwright-core && brew install gifski
node docs/demo/record.mjs                # every scene → docs/media/*.gif
open "docs/demo/index.html?scene=approve"   # live preview in the browser
```

## License

[MIT](LICENSE) © Sen Hu

<sub>Notchling is an independent project and is not affiliated with Anthropic or OpenAI. Claude and Claude Code are trademarks of Anthropic. Codex is a trademark of OpenAI.</sub>
