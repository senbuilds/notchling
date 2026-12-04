<div align="center">

<img src="docs/media/icon.png" width="128" alt="Notchling">

# Notchling

在 macOS 的刘海和灵动岛里显示 Claude Code、Codex 和 Grok Bot 的工作状态。

[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?style=flat-square&logo=apple&logoColor=white)](#安装)
[![Universal](https://img.shields.io/badge/Apple%20芯片%20%2B%20Intel-通用-000000?style=flat-square)](#安装)
[![Notarized](https://img.shields.io/badge/苹果公证-已通过-000000?style=flat-square)](#安装)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?style=flat-square&logo=swift&logoColor=white)](Package.swift)
[![Claude Code](https://img.shields.io/badge/Claude%20Code-支持-D97757?style=flat-square)](#安装)
[![Codex](https://img.shields.io/badge/Codex%20CLI-支持-10A37F?style=flat-square)](#安装)
[![Grok Bot](https://img.shields.io/badge/Grok%20Bot-支持-000000?style=flat-square)](#灵动岛-macbook)
[![License: MIT](https://img.shields.io/badge/license-MIT-30D158?style=flat-square)](LICENSE)

[English](README.md) · **简体中文**

<br>

<img src="docs/media/island-hero.gif" width="780" alt="摄像头旁边的灵动岛：Claude Code 依次思考、执行命令、回复、请求授权、完成，旁边小圆圈里是一个 Grok Bot 会话">

</div>

<br>

我平时会同时开好几个 Claude Code 和 Codex 会话，各占一个终端。它们干几分钟就会停下来要权限，或者已经干完了，我往往要过十来分钟切回去才发现。

所以做了 Notchling，把这些状态放到屏幕顶部、摄像头周围。agent 干活时，摄像头旁边的小点阵会显示是哪个 agent、它在做什么，另一边用一个词写出状态。agent 需要你处理时，点阵变黄并响一声；干完时变绿。权限请求直接在那里弹出卡片，点一下就能允许或拒绝，不用切走当前窗口。

带灵动岛开孔的 MacBook、带刘海的 MacBook 和外接显示器都能用，支持 Claude Code、Codex 和 Grok Bot。

## 功能

- 显示 agent 当前在做什么：思考、读文件、改文件、跑命令、联网、开子任务、压缩上下文、输出回复，每种都有自己的图标和颜色。
- 在刘海里回应权限请求：「拒绝」「总是允许」「允许」，或者点「去终端」照原来的方式处理。`AskUserQuestion` 也能在这里答，支持多选和连续几道题。
- 鼠标移到刘海上，会列出所有会话：项目、状态，以及正在跑的命令或最后一句回复。点一下会话，就会切到它的终端。
- 卡片底部显示套餐用量：Claude 的 5 小时和每周额度、Codex 的限额，以及各自什么时候重置。
- 只在两种情况下出声：agent 需要你，或者 agent 干完了。
- 空闲时 CPU 占用约 0.1%，hook 每个事件大约多花 20 毫秒。
- 也能显示 Grok Bot 的对话：bot 是在干活、在回复，还是在等你（只显示状态）。
- 不需要账号，不做统计，自己不联网。所有状态都放在 `~/.config/notchling`。

## 灵动岛 MacBook

新款 MacBook Pro 的摄像头是一个小开孔，不再是刘海。Notchling 会根据屏幕的安全区域量出开孔大小，自动换成灵动岛的样式；有刘海的 MacBook 和没有刘海的显示器，仍然是上面介绍的样子。

- 灵动岛的尺寸和 macOS 自己显示实时活动时一样：高 33 pt，离屏幕上沿 6.5 pt，两端全圆，外面有一圈细描边，agent 工作时描边会缓慢地明暗变化。
- 摄像头左边是一个圆形点阵，显示是哪个 agent 在工作：Claude Code 是星号，Codex 是 `>_`，Grok Bot 是字母 G，各用自己的颜色。状态在图标里表现：思考时光从中心往外扩散，跑工具时点在闪，输出回复时一道光扫过。需要你处理时图标变黄并闪烁，出错时变红，完成时变绿。

  <img src="docs/media/island-agents.gif" width="720" alt="三个图标：Claude Code 在思考，Codex 在跑工具，Grok Bot 在回复">

  <img src="docs/media/island-states.gif" width="720" alt="同一个图标的所有状态：思考、执行、回复、等待授权、出错、完成">

- 摄像头右边用一个英文单词写出状态（*Thinking*、*Running*、*Approve?*），上面有一道光从左往右扫过。左右两边各按自己的内容定宽。
- 如果还有第二个会话在工作，它会显示成灵动岛旁边的一个小圆圈，和 iPhone 同时显示两个实时活动的方式一样。鼠标移到灵动岛或小圆圈上，会弹出那一个会话的卡片。
- macOS 自己在灵动岛里显示内容时（正在播放、iPhone 的实时活动），Notchling 会退到它旁边的小圆圈里，不会被盖住。为了知道系统的灵动岛在哪里，agent 工作期间 Notchling 大约每秒查看一次屏幕顶部的一条像素，这需要"屏幕录制"权限。不给这个权限，其他功能照常可用，只是系统的灵动岛可能会盖住 Notchling。

  <img src="docs/media/island-aside.gif" width="720" alt="macOS 开始显示正在播放，Notchling 收进摄像头，再以小圆圈的形式出现在系统灵动岛旁边，之后恢复">

这一节的动画都是从 [`docs/demo/island.html`](docs/demo/island.html) 录制的，它用 App 里同样的尺寸、颜色和节奏画出灵动岛。下载后用浏览器打开就能看到实时效果（`?scene=hero`、`agents`、`states` 或 `aside`）。

## 截图

在有刘海的 MacBook 上，刘海本身会长成胶囊：

<img src="docs/media/hero-zh.gif" width="780" alt="Claude Code 工作时刘海变成胶囊，需要授权时弹出卡片，悬停时列出所有会话">

<table>
<tr>
<td width="50%" valign="top">
<img src="docs/media/states.gif" alt="紧凑胶囊的所有状态"><br>
所有状态。图标用的是 SF Symbols 和系统自带的动画。
</td>
<td width="50%" valign="top">
<img src="docs/media/approve.gif" alt="在刘海里批准和拒绝两个 agent 的请求"><br>
两个 agent 同时要权限，第二个会等你处理完第一个。
</td>
</tr>
<tr>
<td width="50%" valign="top">
<img src="docs/media/question.gif" alt="回答 AskUserQuestion 的单选和多选"><br>
回答 <code>AskUserQuestion</code>：先一道单选，再一道多选。
</td>
<td width="50%" valign="top">
<img src="docs/media/sessions.gif" alt="悬停刘海查看所有会话和套餐用量"><br>
鼠标移到刘海上，显示所有会话和套餐用量。
</td>
</tr>
<tr>
<td width="50%" valign="top">
<img src="docs/media/ambient.gif" alt="极光模式：彩色光从刘海洒出"><br>
极光模式，默认关闭。打开后刘海下方会透出当前状态的颜色。
</td>
<td width="50%" valign="top">
<img src="docs/media/pill.gif" alt="没有刘海的外接屏上显示小胶囊"><br>
没有刘海的显示器上，会在菜单栏中间显示一个小胶囊。
</td>
</tr>
</table>

## 安装

需要 macOS 14 或更新版本（有没有刘海都行），并且装了 [Claude Code](https://docs.claude.com/en/docs/claude-code)、[Codex CLI](https://github.com/openai/codex) 0.152 以上，或者两个都装。在「终端」里粘贴这一行：

```sh
curl -fsSL https://raw.githubusercontent.com/senbuilds/notchling/main/get.sh | bash
```

它会从 GitHub 下载最新版本。App 已经签名并通过苹果公证，打开时不会弹警告，也不需要装 Xcode 或其他工具。如果是 macOS 14，它还会顺便下载 `jq`（更新的系统自带）。

<details>
<summary>想自己从源码编译</summary>

需要先装 Xcode 命令行工具（`xcode-select --install`）。

```sh
git clone https://github.com/senbuilds/notchling.git
cd notchling
./install.sh
```
</details>

安装时会把 App 复制到 `/Applications`，加一个 LaunchAgent 让它开机启动，再把 hook 登记进去：

| Agent | 文件 | 说明 |
|---|---|---|
| Claude Code | `~/.claude/settings.json` | 装完马上生效。如果你已经配了 statusline，它照常运行，Notchling 只读取其中的用量数据。 |
| Codex | `~/.codex/hooks.json` | 只在 `~/.codex` 存在时写入。Codex 只运行你信任过的 hook，需要在 Codex 里运行一次 `/hooks`，批准这一项。 |

更新时再运行一次同样的命令就行（从源码编译的话，就 `git pull && ./install.sh`）。它只替换自己的 hook 条目，不会重复添加。不想接 Codex 的话，加上 `--no-codex`：`… | bash -s -- --no-codex`。

卸载可以在源码目录里运行 `uninstall.sh`，或者运行：

```sh
curl -fsSL https://raw.githubusercontent.com/senbuilds/notchling/main/uninstall.sh | bash
```

原来的 statusline 也会恢复。加 `--purge` 会连配置文件一起删除。

## 状态

| 状态 | 图标 | 什么时候出现 |
|---|---|---|
| 思考中 | 星光，紫色 | 两次工具调用之间，还没开始输出 |
| 读取 / 搜索 | 波形，蓝色 | `Read`、`Grep`、`Glob`、`list_dir` 等 |
| 编辑 | 波形，橙色 | `Edit`、`Write`、`apply_patch` 等 |
| 执行 | 波形，青色 | `Bash`、`shell`、`exec_command` 等 |
| 联网 | 波形，靛蓝 | `WebFetch`、`WebSearch` |
| 子任务 | 波形，粉色 | 子 agent（`Task`、`spawn_agent`） |
| 整理上下文 | 循环箭头 | 压缩上下文 |
| 回复中 | 省略号 | 正在输出文字 |
| **等你授权** | 举手 | 权限请求（响铃，弹出卡片） |
| **等你回答** | 问号气泡 | `AskUserQuestion`（响铃，弹出卡片） |
| 工具失败 / 出错 | 红色三角 | 工具报错、限流、认证或账单出错 |
| **完成** | 绿色对勾 | 这一轮结束（响铃，然后淡出） |

同时有几个会话在跑时，刘海显示最紧急的那个，顺序是：授权、出错、工具调用、回复、思考、完成。

## 配置

配置文件是 `~/.config/notchling.json`。每一项都可以不写，保存后马上生效。

```jsonc
{
  "language": "auto",        // "auto" | "en" | "zh"
  "theme": "system",         // "system"（Apple 深色配色）| "catppuccin"
  "ambient": false,          // 极光模式
  "hoverExpand": true,       // 鼠标移上去时显示会话卡片
  "approveInNotch": true,    // 在卡片里处理权限请求和提问
  "showUsage": true,         // 卡片底部显示套餐用量
  "screens": "all",          // "all"（无刘海屏显示小胶囊）| "notch" | "main"
  "soundEnabled": true,
  "soundVolume": 0.5,

  // Apple 没有公布刘海的尺寸，下面几项要自己对着屏幕调
  "heightPadding": 0,        // 比刘海多出的高度（pt）
  "widthPadding": 0,         // 比刘海多出的宽度（pt）
  "padOuter": 5,             // 图标和计时到胶囊外边缘的距离
  "padInner": 2,             // 图标和计时到刘海边缘的距离
  "plateColor": "#000000",   // 调整时改成 "#BBBBBB"，就能看到真实刘海的位置

  // 灵动岛 MacBook
  "cutout": "auto",          // "auto" | "notch" | "island"
  "detectSystemIsland": true,// 系统灵动岛在显示时退到旁边（需要屏幕录制权限）
  "islandTopGap": 6.5,       // 灵动岛到屏幕上沿（pt）
  "islandBottomGap": 0.5,    // 灵动岛到菜单栏底边（pt）
  "keylineWidth": 1,         // 描边宽度（pt）
  "keylineAlpha": 0.16,
  "keylineTint": "system",   // "system"（灰色）| "state"（按状态着色）
  "agentColors": true        // 干活时按 agent 着色：Claude 橙、Codex 绿、Grok 银白
}
```

想听听两种提示音：`/Applications/Notchling.app/Contents/MacOS/Notchling --test-sound`

## 原理

```
Claude Code ─┐   hook 事件 JSON                         每个会话一个文件
             ├──────────────────▶  hook.sh  ─────────▶  ~/.config/notchling/sessions/<id>.json
Codex ───────┘                       ▲  │                              │ 监听
                                     │  │ <id>.ask                     ▼
                           <id>.reply│  └──────────────────────▶  Notchling.app（AppKit + Core Animation）
                                     └──────────── 你的点击 ─────────────┘
```

agent 每发生一个事件，就会调用一次 `hooks/hook.sh`。脚本读取事件 JSON，只跑一次 `jq`，然后更新这个会话的状态文件。写文件时加了锁，因为 Claude Code 偶尔会在同一瞬间触发两个事件。脚本总是以 0 退出，所以就算 Notchling 出了问题，agent 也照常工作。

只有权限请求时 hook 会停下来等：它写一个 `.ask` 文件，然后等 App 在你点击后写回 `.reply`。如果你点了「去终端」，5 分钟内没有回应，或者 App 没在运行，hook 就什么都不返回，agent 照常在终端里问你。

App 监听会话目录，进程已经退出的会话会被清掉。它用 transcript 文件的修改时间判断会话是否还活着。胶囊是一个连续曲率圆角的 `CAShapeLayer`，用弹簧动画变形。用量数据有两个来源：Claude Code 发给 statusline 命令的数据（hook 会原样转给你自己的 statusline），以及 `codex app-server`。

Grok Bot 没有 hook。它的 bot 跑在云端，桌面客户端会把每个对话在本机存一份副本，放在 `~/Library/Application Support/Grok Bot/sand-client-persistence`。Grok Bot 运行时，Notchling 从这里读取对话、bot 的名字和每周用量，并根据最新的几条记录判断状态：有没回答的表单或选项，说明它在等你；最新的是你的消息（或者你刚提交的表单），说明它在干活；最近有回复，说明它在输出。同一目录里的凭据文件，Notchling 从来不读。这份缓存是 Grok Bot 内部使用的格式，升级后可能会变；如果读不出来，Grok 的会话就不显示。Grok 的会话只显示状态，需要回答时请到 Grok Bot 里操作。

## 常见问题

<details>
<summary><b>hook 会拖慢 agent 吗？</b></summary>

会慢一点。每个事件大约 20 毫秒，主要是 `jq` 的启动时间。一轮对话通常有 25 个左右的事件，加起来大约半秒。子任务事件不调用 `jq`。
</details>

<details>
<summary><b>没有刘海的 Mac 或外接显示器能用吗？</b></summary>

能。默认的 `"screens": "all"` 会在每块屏幕上显示。没有刘海的屏幕，会在菜单栏中间显示一个小胶囊。
</details>

<details>
<summary><b>胶囊和刘海没对齐。</b></summary>

把 `"plateColor"` 改成 `"#BBBBBB"`，就能看到后面真实的刘海。调整 `heightPadding` 和 `widthPadding`，直到边缘对齐，再把颜色改回黑色。
</details>

<details>
<summary><b>Codex 没反应。</b></summary>

Codex 只运行你信任过的 hook。在 Codex 里运行 `/hooks`，批准 Notchling 这一项。每次更新后都要重新批准一次，因为 hook 文件变了。
</details>

<details>
<summary><b>我在终端里处理了授权，卡片却没收起来。</b></summary>

正常情况下一两秒内会自己收起。在终端里按 <kbd>Esc</kbd> 拒绝时，Claude Code 不会发出 hook 事件，所以 Notchling 改为观察 transcript：它一有新内容写入，就说明请求已经处理了。
</details>

<details>
<summary><b>什么都不显示。</b></summary>

先用 `pgrep -x Notchling` 看它在不在运行。不在的话，用 `log show --last 2m --predicate 'process == "Notchling"'` 查看日志。重新编译后请用 `./install.sh` 重启，不要用 `pkill`，否则 LaunchAgent 会把旧版本重新拉起来。
</details>

## 开发

```sh
swift build          # Swift 6，开了严格并发检查；装命令行工具就够了
./install.sh         # 编译、安装、重启
CLAUDE_CONFIG_DIR=/tmp/cc ./install.sh   # 用一份临时的 Claude 配置试装
scripts/release.sh --publish             # 签名、公证的通用版本 → GitHub Release（需要 Xcode）
```

这里的 GIF 不是录屏。[`docs/demo`](docs/demo) 里有一份用网页还原的界面，形状、弹簧参数和配色都和 Swift 代码一致。它用虚拟时钟驱动，逐帧截图后合成 GIF：

```sh
swift docs/demo/export-symbols.swift     # 把 SF Symbols 导出成本地 PNG（不提交）
npm i -g playwright-core && brew install gifski
node docs/demo/record.mjs                # 所有场景 → docs/media/*.gif
open "docs/demo/index.html?scene=approve&lang=zh"   # 在浏览器里实时预览
```

## 许可

[MIT](LICENSE) © Sen Hu

<sub>Notchling 是独立项目，与 Anthropic 和 OpenAI 没有关系。Claude 和 Claude Code 是 Anthropic 的商标，Codex 是 OpenAI 的商标。</sub>
