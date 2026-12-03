// Accent colours per state.
//
// "system" uses Apple's dark-mode semantic palette (the values from the HIG
// colour tables) so the island reads like a native control. "catppuccin" is
// the Frappé palette for people whose terminal already looks like that.

import AppKit

@MainActor
struct Theme {
    var thinking: NSColor
    var streaming: NSColor
    var reading: NSColor
    var editing: NSColor
    var running: NSColor
    var web: NSColor
    var subagent: NSColor
    var permission: NSColor
    var done: NSColor
    var error: NSColor
    var compacting: NSColor

    private static func rgb(_ r: Int, _ g: Int, _ b: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
    }

    static let system = Theme(
        thinking:   rgb(255, 172, 38),   // LED amber, after the dot-matrix "Thinking" badge
        streaming:  rgb(64, 200, 224),   // systemTeal
        reading:    rgb(10, 132, 255),   // systemBlue
        editing:    rgb(255, 159, 10),   // systemOrange
        running:    rgb(64, 200, 224),   // systemTeal
        web:        rgb(94, 92, 230),    // systemIndigo
        subagent:   rgb(255, 55, 95),    // systemPink
        permission: rgb(255, 214, 10),   // systemYellow
        done:       rgb(48, 209, 88),    // systemGreen
        error:      rgb(255, 69, 58),    // systemRed
        compacting: rgb(94, 92, 230)     // systemIndigo
    )

    static let catppuccin = Theme(
        thinking:   rgb(202, 158, 230),  // mauve
        streaming:  rgb(133, 193, 220),  // sapphire
        reading:    rgb(140, 170, 238),  // blue
        editing:    rgb(239, 159, 118),  // peach
        running:    rgb(129, 200, 190),  // teal
        web:        rgb(202, 158, 230),  // mauve
        subagent:   rgb(238, 190, 190),  // flamingo
        permission: rgb(229, 200, 144),  // yellow
        done:       rgb(166, 209, 137),  // green
        error:      rgb(231, 130, 132),  // red
        compacting: rgb(186, 187, 241)   // lavender
    )

    static var current: Theme {
        Config.shared.theme == "catppuccin" ? catppuccin : system
    }
}
