// The island's leading mark: a round dot-matrix display — a 7×7 grid cut to a
// disc (3·5·7·7·7·5·3 = 37 dots), after the "Thinking"
// LED badge (dark amber dots, a hot core with bloom, light moving through the
// grid). Every state is a pattern on the same grid, so changes read as one
// display switching programmes rather than icons swapping.
//
//   thinking     light ripples out from the centre in diamonds
//   tool         dots twinkle at random
//   streaming    a bright column sweeps left to right
//   compacting   ripples run inward
//   permission   "!" pulsing            question   "?" pulsing
//   done         a tick lights dot by dot, once
//   error        "×", one small shake
//
// Coloured by state (the card's dot and label share it). Dim dots are the hue
// at ~20 %, hot dots run toward white. Every animation lives on one shared
// clock, so re-adding it (a state flip) continues instead of jumping, and all
// of it runs in the render server — no timers, no CPU.

import AppKit
import QuartzCore

@MainActor
final class AgentGlyph: NSView {
    static func supports(_ agent: String) -> Bool { true }

    private static let n = 7
    private var dots: [CALayer] = []       // row-major, row 0 at the top
    /// Distance from the centre in dots; the disc keeps everything within 3.2.
    private static func dist(_ i: Int) -> Double {
        let dr = Double(i / n - n / 2), dc = Double(i % n - n / 2)
        return (dr * dr + dc * dc).squareRoot()
    }
    private static let inDisc: [Bool] = (0..<(n * n)).map { dist($0) <= 3.2 }
    private var key = ""
    /// The agent's mark, when it has one: patterns then play inside it only,
    /// over a mark that stays lit, so the shape always says who is working.
    private var mask: Set<Int>?

    /// Resting brightness of a dot: the mark half-lit, everything else dark
    /// (with no mark, the disc's rim a touch brighter, like the badge).
    private func base(_ i: Int) -> CGFloat {
        if let m = mask { return m.contains(i) ? 0.5 : 0 }
        return corner(i) ? 0.12 : 0
    }
    private func plays(_ i: Int) -> Bool { Self.inDisc[i] && (mask?.contains(i) ?? true) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for i in 0..<(Self.n * Self.n) {
            let d = CALayer()
            d.isHidden = !Self.inDisc[i]
            d.shadowOffset = .zero
            d.shadowRadius = 2.2
            d.shadowOpacity = 0
            layer?.addSublayer(d)
            dots.append(d)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let side = min(bounds.width, bounds.height)
        let pitch = side / CGFloat(Self.n)
        let size = pitch * 0.86
        let x0 = bounds.midX - side / 2, yTop = bounds.midY + side / 2
        for r in 0..<Self.n {
            for c in 0..<Self.n {
                let d = dots[r * Self.n + c]
                d.frame = CGRect(x: x0 + CGFloat(c) * pitch + (pitch - size) / 2,
                                 y: yTop - CGFloat(r + 1) * pitch + (pitch - size) / 2,
                                 width: size, height: size)
                d.cornerRadius = size / 2                        // round dots
                d.shadowPath = CGPath(ellipseIn: d.bounds, transform: nil)
            }
        }
        CATransaction.commit()
    }

    // MARK: - Colour

    /// level 0 = unlit dot, 1 = the hue, beyond 1 toward white (hot core).
    private func ink(_ hue: NSColor, _ level: CGFloat) -> CGColor {
        let h = hue.usingColorSpace(.sRGB) ?? hue
        if level <= 1 {
            let k = 0.15 + 0.85 * max(0, level)
            return NSColor(srgbRed: h.redComponent * k, green: h.greenComponent * k,
                           blue: h.blueComponent * k, alpha: 1).cgColor
        }
        let w = min(1, level - 1) * 0.8
        return NSColor(srgbRed: h.redComponent + (1 - h.redComponent) * w,
                       green: h.greenComponent + (1 - h.greenComponent) * w,
                       blue: h.blueComponent + (1 - h.blueComponent) * w, alpha: 1).cgColor
    }

    // MARK: - Glyphs

    private static func bitmap(_ rows: [String]) -> Set<Int> {
        var s = Set<Int>()
        for (r, row) in rows.enumerated() {
            for (c, ch) in row.enumerated() where ch == "#" { s.insert(r * n + c) }
        }
        return s
    }
    private static let bang  = bitmap(["...#...", "...#...", "...#...", "...#...", "...#...", ".......", "...#..."])
    private static let quest = bitmap(["..###..", ".#...#.", ".....#.", "....#..", "...#...", ".......", "...#..."])
    private static let cross = bitmap([".......", ".#...#.", "..#.#..", "...#...", "..#.#..", ".#...#.", "......."])
    // Agent marks, drawn on the disc. Generic signs, not the companies' logos
    // (Anthropic's trademark rules forbid altering theirs, and this ships
    // publicly): the asterisk Claude Code spins while it works, a terminal
    // prompt for Codex, a G for Grok.
    private static let claudeMark = bitmap(["...#...", ".#.#.#.", "..###..", "#######", "..###..", ".#.#.#.", "...#..."])
    private static let codexMark  = bitmap([".......", ".#.....", "..#....", "...#...", "..#....", ".#.###.", "......."])
    private static let grokMark   = bitmap(["..###..", ".#...#.", "#......", "#..###.", "#....#.", ".#...#.", "..###.."])
    static func mark(for agent: String) -> Set<Int>? {
        switch agent {
        case "claude": return claudeMark
        case "codex":  return codexMark
        case "grok":   return grokMark
        default:       return nil
        }
    }

    private static let tick  = bitmap([".......", ".......", "......#", ".#...#.", "..#.#..", "...#...", "......."])

    // MARK: - Programmes

    func show(phase: Phase, tint: NSColor, agent: String = "claude") {
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let k = "\(phase)|\(tint.description)|\(agent)|\(reduce)"
        guard k != key else { return }
        key = k
        mask = Self.mark(for: agent)

        let fade = CATransition()
        fade.type = .fade
        fade.duration = reduce ? 0 : 0.18
        layer?.add(fade, forKey: "state")

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, d) in dots.enumerated() {
            d.removeAllAnimations()
            d.backgroundColor = ink(tint, base(i))
            d.shadowColor = tint.cgColor
            d.shadowOpacity = 0
        }
        layer?.removeAnimation(forKey: "shake")
        CATransaction.commit()

        switch phase {
        case .working:               ripple(tint, inward: false, reduce: reduce)
        case .compacting:            ripple(tint, inward: true, reduce: reduce)
        case .tool, .subagent:       twinkle(tint, reduce: reduce)
        case .streaming:             sweep(tint, reduce: reduce)
        // With an agent mark the mark itself carries the alert: it turns the
        // state's colour and pulses, so you still see *who* needs you.
        case .permission:            glyph(mask ?? Self.bang, tint, pulse: !reduce)
        case .question:              glyph(mask ?? Self.quest, tint, pulse: !reduce)
        case .failed, .error:        glyph(mask ?? Self.cross, tint, pulse: false); if !reduce { shake() }
        case .done:                  drawTick(tint, reduce: reduce)
        case .idle:                  break
        }
    }

    /// The disc's rim glows a touch, like the badge's brighter corners.
    private func corner(_ i: Int) -> Bool { Self.dist(i) > 2.9 }

    /// Repeating animation on the shared clock: re-added later, it picks up
    /// where it would have been.
    private func onClock(_ a: CAAnimation) {
        let now = CACurrentMediaTime()
        a.beginTime = now - now.truncatingRemainder(dividingBy: a.duration)
        a.fillMode = .backwards
        a.repeatCount = .infinity
    }

    /// One dot's flash within a cycle: dim until `at`, up to `peak`, back down.
    private func flash(_ d: CALayer, _ hue: NSColor, base: CGFloat, peak: CGFloat,
                       at: Double, rise: Double, fall: Double, period: Double) {
        let p0 = max(0, min(at, 0.999)), p1 = min(p0 + rise, 0.999), p2 = min(p1 + fall, 1)
        let times = [0, p0, p1, p2, 1].map { NSNumber(value: $0) }
        let c = CAKeyframeAnimation(keyPath: "backgroundColor")
        c.values = [base, base, peak, base, base].map { ink(hue, $0) }
        c.keyTimes = times
        let g = CAKeyframeAnimation(keyPath: "shadowOpacity")
        let glow = Float(max(0, min(1, (peak - 0.5) / 0.7)))
        g.values = [0, 0, glow, 0, 0]
        g.keyTimes = times
        let grp = CAAnimationGroup()
        grp.animations = [c, g]
        grp.duration = period
        onClock(grp)
        d.add(grp, forKey: "programme")
    }

    private func ripple(_ hue: NSColor, inward: Bool, reduce: Bool) {
        for (i, d) in dots.enumerated() where plays(i) {
            let dist = Self.dist(i)                                             // 0…3.2, rings
            let level: CGFloat = 2.0 - CGFloat(dist) * 0.38                     // hot centre → dim rim
            guard !reduce else {
                if dist <= 1 { d.backgroundColor = ink(hue, level); d.shadowOpacity = 0.7 }
                continue
            }
            let step = (inward ? 3.2 - dist : dist) * 0.14
            flash(d, hue, base: base(i), peak: max(0.35, level + (mask == nil ? 0 : 0.3)),
                  at: step, rise: 0.07, fall: 0.32, period: 1.9)
        }
    }

    private func twinkle(_ hue: NSColor, reduce: Bool) {
        var rng = SplitMix(seed: 0x5EED)
        for (i, d) in dots.enumerated() where plays(i) {
            let active = rng.unit() < (mask == nil ? 0.6 : 0.8)
            guard active, !reduce else { continue }
            let period = 1.1 + rng.unit() * 1.4
            flash(d, hue, base: base(i), peak: 1.2 + CGFloat(rng.unit()) * 0.8,
                  at: rng.unit() * 0.75, rise: 0.06, fall: 0.34, period: period)
        }
    }

    private func sweep(_ hue: NSColor, reduce: Bool) {
        for (i, d) in dots.enumerated() where plays(i) {
            let c = i % Self.n, r = i / Self.n
            let level: CGFloat = 1.9 - CGFloat(abs(r - Self.n / 2)) * 0.2
            guard !reduce else { continue }
            flash(d, hue, base: base(i), peak: level,
                  at: Double(c) * 0.1, rise: 0.06, fall: 0.26, period: 1.3)
        }
    }

    private func glyph(_ on: Set<Int>, _ hue: NSColor, pulse: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for i in on {
            dots[i].backgroundColor = ink(hue, 1.7)
            dots[i].shadowOpacity = 0.9
        }
        CATransaction.commit()
        guard pulse else { return }
        for i in on {
            let c = CAKeyframeAnimation(keyPath: "backgroundColor")
            c.values = [ink(hue, 1.9), ink(hue, 0.6), ink(hue, 1.9)]
            c.keyTimes = [0, 0.5, 1]
            c.timingFunctions = [CAMediaTimingFunction(name: .easeInEaseOut),
                                 CAMediaTimingFunction(name: .easeInEaseOut)]
            let g = CAKeyframeAnimation(keyPath: "shadowOpacity")
            g.values = [1, 0.1, 1]
            g.keyTimes = [0, 0.5, 1]
            let grp = CAAnimationGroup()
            grp.animations = [c, g]
            grp.duration = 1.2
            onClock(grp)
            dots[i].add(grp, forKey: "programme")
        }
    }

    /// The tick lights stroke by stroke (left to right), then stays.
    private func drawTick(_ hue: NSColor, reduce: Bool) {
        let order = (mask ?? Self.tick).sorted { ($0 % Self.n) < ($1 % Self.n) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for i in order {
            dots[i].backgroundColor = ink(hue, 1.7)
            dots[i].shadowOpacity = 0.9
        }
        CATransaction.commit()
        guard !reduce else { return }
        let now = CACurrentMediaTime()
        for (k, i) in order.enumerated() {
            let c = CABasicAnimation(keyPath: "backgroundColor")
            c.fromValue = ink(hue, 0)
            c.toValue = ink(hue, 1.8)
            c.duration = 0.12
            c.beginTime = now + Double(k) * 0.06
            c.fillMode = .backwards
            dots[i].add(c, forKey: "draw")
        }
    }

    private func shake() {
        let s = CAKeyframeAnimation(keyPath: "transform.translation.x")
        s.values = [0, -1.6, 1.6, -1, 1, 0]
        s.duration = 0.4
        layer?.add(s, forKey: "shake")
    }
}

/// Small deterministic RNG: the twinkle pattern is the same every time.
private struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
}
