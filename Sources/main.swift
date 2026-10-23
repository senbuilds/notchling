// Notchling — a notch indicator for coding agents (Claude Code, Codex).
//
// The hook (hooks/hook.sh) turns agent events into per-session state files;
// this app watches the directory and draws the aggregate in the notch.
//
// AppKit + Core Animation rather than SwiftUI: CAShapeLayer paths animate the
// capsule morph smoothly, and the whole thing builds with Command Line Tools.

import AppKit

if CommandLine.arguments.contains("--test-sound") {
    Config.load()
    Chime.shared.audition()
    exit(0)
}
if CommandLine.arguments.contains("--version") {
    print("Notchling \(Version.string)")
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
