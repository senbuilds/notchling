<div align="center">

<img src="docs/media/icon.png" width="128" alt="Notchling">

# Notchling

A notch and Dynamic Island status indicator for Claude Code, Codex and Grok Bot on macOS.

[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?style=flat-square&logo=apple&logoColor=white)](#install)
[![Universal](https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-000000?style=flat-square)](#install)
[![Notarized](https://img.shields.io/badge/notarized-by%20Apple-000000?style=flat-square)](#install)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?style=flat-square&logo=swift&logoColor=white)](Package.swift)
[![Claude Code](https://img.shields.io/badge/Claude%20Code-supported-D97757?style=flat-square)](#install)
[![Codex](https://img.shields.io/badge/Codex%20CLI-supported-10A37F?style=flat-square)](#install)
[![Grok Bot](https://img.shields.io/badge/Grok%20Bot-supported-000000?style=flat-square)](#on-dynamic-island-macbooks)
[![License: MIT](https://img.shields.io/badge/license-MIT-30D158?style=flat-square)](LICENSE)

**English** · [简体中文](README.zh.md)

<br>

<img src="docs/media/island-hero.gif" width="780" alt="The island beside the camera: Claude Code thinks, runs a command, replies, asks for approval and finishes, while a Grok Bot session waits in a circle beside it">

</div>

<br>

I usually have a few Claude Code and Codex sessions running at once, each in its own terminal. They work for a few minutes and then stop to ask for a permission, or they finish, and I find out ten minutes later when I happen to switch back.

Notchling shows their status at the top of the screen, around the camera. While an agent works, a small dot-matrix display beside the camera shows which agent it is and what it is doing, and a word on the other side names the state. When an agent needs you, the display turns yellow and a short chime plays; when it is done, it turns green. A permission request opens a card right there, and you can allow or deny it without leaving the window you're in.

It works on MacBooks with a Dynamic Island camera cutout, on MacBooks with a notch, and on external displays, and it follows Claude Code, Codex and Grok Bot.

## What it does

- Shows the current step of the agent: thinking, reading, editing, running a command, browsing, running subagents, compacting context, replying. Each has its own icon and color.
- Lets you answer permission prompts from the notch (*Deny*, *Always allow*, *Allow*, or *In terminal* to answer the usual way). `AskUserQuestion` works too, including multi-select and several questions in a row.
- When you hover over the notch, lists every session with its project, state, and the command it's running or the last thing it said. Click a session to bring its terminal to the front.
- Shows plan usage at the bottom of that card: Claude's 5-hour and weekly limits, Codex's rate limits, and when each one resets.
- Plays a sound only for two things: an agent needs you, or an agent is done.
- Uses about 0.1% CPU when idle. The hook adds roughly 20 ms per agent event.
- Also shows Grok Bot conversations: whether a bot is working, writing or waiting for you (status only).
- Has no account, no analytics and no network code of its own. All state is in `~/.config/notchling`.

## On Dynamic Island MacBooks

Newer MacBook Pros have a small camera cutout instead of a notch. Notchling measures the cutout from the screen's safe area and switches to an island layout on its own; MacBooks with a notch and displays without one keep the layout above.

- The island is drawn to the same size as the one macOS uses for its own Live Activities: 33 pt tall, 6.5 pt below the top edge, fully rounded, with a thin keyline that slowly brightens and dims while an agent works.
- On the left of the camera is a round dot-matrix display that shows which agent is working: an asterisk for Claude Code, `>_` for Codex, a G for Grok Bot, each in its own colour. The state plays inside the mark: light ripples out while it thinks, dots flicker while it runs a tool, a band sweeps across while it writes. When it needs you, the mark turns yellow and pulses; when it fails, it turns red; when it finishes, it turns green.

  <img src="docs/media/island-agents.gif" width="720" alt="The three marks: Claude Code thinking, Codex running a tool, Grok Bot replying">

  <img src="docs/media/island-states.gif" width="720" alt="One mark in every state: thinking, running, replying, waiting for approval, failed, done">

- On the right of the camera is the state in a word (*Thinking*, *Running*, *Approve?*) with a band of light moving through it. Each side is only as wide as what it holds.
- If a second session is busy, it appears as a small circle beside the island, the way iPhone shows a second Live Activity. Hovering over the island or the circle opens a card for that session only.
- When macOS shows its own activity in the island (Now Playing, an iPhone Live Activity), Notchling moves into the circle beside it instead of being covered. To see where the system's island is, Notchling looks at one strip of pixels at the top of the screen about once a second while an agent is active. This needs the Screen Recording permission. Without it, everything else still works, but the system's island can cover Notchling's.

  <img src="docs/media/island-aside.gif" width="720" alt="macOS starts showing Now Playing; Notchling folds into the camera and reappears as a circle beside the system's island, then comes back">

The animations in this section are recorded from [`docs/demo/island.html`](docs/demo/island.html), which draws the island with the app's own sizes, colours and timings. Download it and open it in a browser to watch it live (`?scene=hero`, `agents`, `states` or `aside`).

## Screenshots

On MacBooks with a notch, the notch itself grows into the capsule:

<img src="docs/media/hero.gif" width="780" alt="The notch grows into a capsule while Claude Code works, opens a card for an approval, and lists every session on hover">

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
  "plateColor": "#000000",   // set to "#BBBBBB" while tuning to see the real notch

  // Dynamic Island MacBooks
  "cutout": "auto",          // "auto" | "notch" | "island"
  "detectSystemIsland": true,// move aside for macOS's own island (needs Screen Recording)
  "islandTopGap": 6.5,       // island to top edge (pt)
  "islandBottomGap": 0.5,    // island to menu bar bottom (pt)
  "keylineWidth": 1,         // the island's outline (pt)
  "keylineAlpha": 0.16,
  "keylineTint": "system",   // "system" (grey) | "state" (tinted by state)
  "agentColors": true        // while working: Claude orange, Codex green, Grok silver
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

Grok Bot has no hooks. Its bots run in the cloud, and the desktop app keeps a local copy of each conversation in `~/Library/Application Support/Grok Bot/sand-client-persistence`. Notchling reads those conversations, the bot names and the weekly usage from there while Grok Bot is running, and works out the state from the newest entries: an unanswered form or choice means it needs you, your latest message (or a form you just submitted) means it is working, and recent replies mean it is writing. It never reads the credential files in the same folder. This cache is internal to Grok Bot and may change with an update; if Notchling can't read it, Grok sessions simply don't appear. Grok sessions show their state only; you answer them in Grok Bot.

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
