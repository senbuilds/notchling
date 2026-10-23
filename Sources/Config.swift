// User-tunable settings — ~/.config/notchling.json, hot-reloaded on save.
//
// Apple does not publish the physical notch size; `safeAreaInsets.top` is the
// *safe area*, not the black glass, and the difference varies per model and
// scaling. The paddings below exist so you can eyeball the seam.

import AppKit

@MainActor
struct Config {
    // — geometry —
    var heightPadding: CGFloat = 0      // capsule taller than safeArea by this much
    var widthPadding: CGFloat  = 0      // capsule wider than the notch by this much
    var padOuter: CGFloat = 5           // content ↔ capsule edge (inside the corner flare)
    var padInner: CGFloat = 2           // content ↔ notch edge
    /// Plate colour. Keep "#000000" so it fuses with the notch; set a light grey
    /// while calibrating and the physical notch shows through as a darker block.
    var plateColor = "#000000"

    // — look —
    /// Aurora mode: coloured glow spilling under the capsule onto the desktop,
    /// plus the sweeping beam and the completion ripple. Set false for the
    /// Dynamic-Island-strict look where all colour stays inside the island.
    var ambient = false
    /// (ambient only) glow intensity ramps from 1.0 to glowMaxBoost over
    /// glowRampSeconds — peripheral hint that a task is running long.
    var glowRampSeconds: Double = 300
    var glowMaxBoost: CGFloat = 1.0
    /// "system" = Apple's dark-mode semantic colours; "catppuccin" = Frappé.
    var theme = "system"
    /// "auto" follows the macOS language; or "en" / "zh".
    var language = "auto"
    /// "all" = every screen (a small pill on screens without a notch),
    /// "notch" = only the notched screen, "main" = only the active main screen.
    var screens = "all"
    /// With screens = "notch" and no notched screen: draw on the main one anyway.
    var fakeNotch = false
    /// Hover to expand (project · agent · steps + what the tool is doing);
    /// click to bring the agent's terminal to the front.
    var hoverExpand = true
    /// Permission prompts and AskUserQuestion show up in the notch with buttons;
    /// the agent waits for the click (or falls back to the terminal after 5 min).
    var approveInNotch = true
    /// Claude / Codex plan usage (5-hour and weekly) at the bottom of the card.
    var showUsage = true

    // — sound — (only "needs approval" and "done" ever make a sound)
    var soundEnabled = true
    var soundVolume: Double = 0.5

    static var shared = Config()

    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/notchling.json")

    static func load() {
        guard let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return }
        var c = Config()
        func num(_ k: String) -> CGFloat? { (obj[k] as? Double).map { CGFloat($0) } }
        if let v = num("heightPadding")   { c.heightPadding = v }
        if let v = num("widthPadding")    { c.widthPadding = v }
        if let v = num("padOuter")        { c.padOuter = v }
        if let v = num("padInner")        { c.padInner = v }
        if let v = obj["plateColor"] as? String   { c.plateColor = v }
        if let v = obj["ambient"] as? Bool        { c.ambient = v }
        if let v = obj["glowRampSeconds"] as? Double { c.glowRampSeconds = v }
        if let v = num("glowMaxBoost")    { c.glowMaxBoost = v }
        if let v = obj["theme"] as? String        { c.theme = v }
        if let v = obj["language"] as? String     { c.language = v }
        if let v = obj["fakeNotch"] as? Bool      { c.fakeNotch = v }
        if let v = obj["screens"] as? String      { c.screens = v }
        if let v = obj["hoverExpand"] as? Bool    { c.hoverExpand = v }
        if let v = obj["approveInNotch"] as? Bool { c.approveInNotch = v }
        if let v = obj["showUsage"] as? Bool      { c.showUsage = v }
        if let v = obj["soundEnabled"] as? Bool   { c.soundEnabled = v }
        if let v = obj["soundVolume"] as? Double  { c.soundVolume = v }
        shared = c
    }

    var plateNSColor: NSColor {
        let h = plateColor.hasPrefix("#") ? String(plateColor.dropFirst()) : plateColor
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return .black }
        return NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255,
                       green:   CGFloat((v >> 8)  & 0xff) / 255,
                       blue:    CGFloat(v & 0xff) / 255, alpha: 1)
    }
}

enum Version {
    static let string = "2.1.0"
}
