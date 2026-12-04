// The capsule: black plate that grows out of the notch, an SF Symbol on the
// left, state + timer on the right. Hovering grows it downward into a card
// (Card.swift) listing every session and the plan usage; an approval or a
// question from an agent opens the card on its own, with buttons.
//
// Rule for the plate: nothing brighter than pure black may ever be drawn on
// it. The physical notch is unlit glass; lighten the plate by even 9 % and the
// notch outline shows through. All glow (ambient mode) is drawn *below* the
// plate's bottom edge, onto the desktop.

import AppKit
import QuartzCore

@MainActor
final class IslandView: NSView {

    private let notchSize: CGSize
    /// What the camera looks like on this screen; `.island` switches the whole
    /// drawing to the floating-pill layout (see Island.swift).
    let shape: ScreenShape
    private var isIsland: Bool { shape.kind == .island }
    /// Where macOS's own island pill is (view x-range), or nil when it's free.
    var systemSpan: ClosedRange<CGFloat>? {
        didSet { if systemSpan != oldValue { render(current) } }
    }

    /// Layer-hosting child holding every CALayer; the icon is a sibling
    /// NSImageView so it can use the system's symbol effects.
    private let canvas = NSView()
    private let halo    = CALayer()          // ambient: wide, soft outer glow
    private let core    = CALayer()          // ambient: tight, bright inner glow
    private let ripple  = CAShapeLayer()     // ambient: completion ring
    private let ripple2 = CAShapeLayer()
    private let beam    = CAGradientLayer()  // ambient: sweeping highlight under the edge
    private let plate   = CAShapeLayer()
    private let bubble  = CAShapeLayer()     // island: the detached minimal circle
    private let sheet   = CAShapeLayer()     // island: a card dropped from the circle
    /// The mouse is on the circle (true) or the pill (false); the card follows it.
    private(set) var hoverOnBubble = false
    private var pillRect = CGRect.zero
    private let bubbleIcon = IconView(frame: .zero)
    private let glyph = AgentGlyph(frame: .zero)        // island: the agent's own spinner
    private let bubbleGlyph = AgentGlyph(frame: .zero)
    /// Island keyline: the thin border Apple draws round a Live Activity in the
    /// Dynamic Island, tinted per HIG/WidgetKit `keylineTint` — here with the
    /// state's colour, breathing. One per shape, morphing with it.
    private let keyline = CAShapeLayer(), bubbleKeyline = CAShapeLayer(), sheetKeyline = CAShapeLayer()
    private var keylineWidth: CGFloat { Config.shared.keylineWidth }
    private(set) var bubbleRect = CGRect.zero
    private var bubbleIsPrimary = false
    private let timer   = CATextLayer()
    /// Island: the state in words beside the camera, a band of light sweeping
    /// through it — the "Thinking" badge's text. `statusHot` is the lit copy,
    /// shown only under the moving mask.
    private let statusText = CATextLayer()
    private let statusHot  = CATextLayer()
    private let statusMask = CAGradientLayer()
    /// 12.5 pt at a 40 pt menu bar, scaled with it (see ScreenShape.k).
    private var statusFont: NSFont { NSFont.systemFont(ofSize: 12.5 * shape.k, weight: .semibold) }
    private let icon    = IconView(frame: .zero)
    private let model: CardModel
    private let card: CardHostingView
    /// The host is taller than any card; the card pins to its top and
    /// reports its own height (CardModel.height), which sizes the plate.
    private let cardHostHeight: CGFloat = 520

    private(set) var current = Display()
    private(set) var capsuleRect = CGRect.zero
    private var lastWidth: CGFloat = 0
    private var lastPath: CGPath?
    private var wasCard = false
    private var lastBoost: CGFloat = 1

    /// The mouse is on the capsule.
    var expanded = false {
        didSet {
            guard expanded != oldValue else { return }
            if !expanded { hoverOnBubble = false }
            syncFocus()
            render(current)
        }
    }

    /// Which shape the mouse is on. Inside the dropped card it stays as it was.
    func hoverMoved(to p: CGPoint) {
        guard isIsland else { return }
        let next: Bool
        if bubbleRect != .zero, bubbleRect.insetBy(dx: -4, dy: -4).contains(p) { next = true }
        else if pillRect != .zero, pillRect.contains(p) { next = false }
        else { return }
        guard next != hoverOnBubble else { return }
        hoverOnBubble = next
        syncFocus()
        if expanded { render(current) }
    }

    /// Island: the hovered shape's own session, not the whole list.
    private func syncFocus() {
        var f: String? = nil
        if isIsland, expanded, current.phase != .idle {
            f = hoverOnBubble && !bubbleIsPrimary ? current.secondId : current.id
        }
        if f != model.focus { model.focus = f }
    }
    var onClick: (() -> Void)?
    /// Called after every render; the app works out whether any card shows.
    var onCardVisibility: (() -> Void)?
    /// true = the circle stands for the shown session, false = the second one.
    var onBubbleClick: ((Bool) -> Void)?

    /// Card showing: on hover when there is something to show, and always while
    /// an agent waits for an answer.
    var showCard: Bool {
        ProcessInfo.processInfo.environment["NOTCHLING_FORCE_CARD"] == "1" ||
        !model.asks.isEmpty || (expanded && Config.shared.hoverExpand && model.hasContent)
    }

    private let cardSide: CGFloat = 20       // card ↔ plate edge
    private let cardTop: CGFloat = 8         // compact row ↔ card
    private let cardBottom: CGFloat = 16
    private let iconSize: CGFloat = 16
    private let flare: CGFloat = 5                             // top corners curling into the menu bar
    private var padOuter: CGFloat { Config.shared.padOuter }   // content ↔ capsule edge
    private var padInner: CGFloat { Config.shared.padInner }   // content ↔ notch edge
    private var ambient: Bool { Config.shared.ambient }
    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private static let timerFont  = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)

    init(notchSize: CGSize, shape: ScreenShape, model: CardModel) {
        self.notchSize = notchSize
        self.shape = shape
        self.model = model
        self.card = CardHostingView(rootView: CardView(model: model))
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        setup()
        // Debug: NOTCHLING_FORCE_HOVER=pill|bubble opens that shape's card.
        if let f = ProcessInfo.processInfo.environment["NOTCHLING_FORCE_HOVER"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.hoverOnBubble = f == "bubble"
                    self.expanded = true
                }
            }
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// The compact row jumps to the shown session's terminal; the card handles its own clicks.
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if isIsland, bubbleRect.contains(p) {
            onBubbleClick?(bubbleIsPrimary)
            return
        }
        if capsuleRect.contains(p), p.y >= bounds.maxY - notchSize.height { onClick?() }
    }

    // MARK: - Setup

    private func setup() {
        canvas.layer = CALayer()
        canvas.wantsLayer = true
        canvas.layer?.masksToBounds = false
        addSubview(canvas)
        guard let root = canvas.layer else { return }

        for l in [halo, core] {
            l.opacity = 0
            l.masksToBounds = false
            l.contentsGravity = .resize   // square soft-edged bitmap stretched into an ellipse
            root.addSublayer(l)
        }
        core.compositingFilter = "plusLighter"

        for r in [ripple, ripple2] {
            r.opacity = 0
            r.fillColor = nil
            r.lineWidth = 2
            root.addSublayer(r)
        }

        // Under the plates and twice as wide: the inner half is covered by the
        // black fill, so exactly `keylineWidth` shows outside the shape.
        for k in [keyline, bubbleKeyline, sheetKeyline] {
            k.fillColor = nil
            k.opacity = 0
            root.addSublayer(k)
        }
        plate.fillColor = Config.shared.plateNSColor.cgColor
        root.addSublayer(plate)
        bubble.fillColor = Config.shared.plateNSColor.cgColor
        bubble.opacity = 0
        root.addSublayer(bubble)
        sheet.fillColor = Config.shared.plateNSColor.cgColor
        sheet.opacity = 0
        root.addSublayer(sheet)

        beam.startPoint = CGPoint(x: 0, y: 0.5)
        beam.endPoint   = CGPoint(x: 1, y: 0.5)
        beam.opacity = 0
        beam.cornerRadius = 1
        root.addSublayer(beam)

        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let texts: [(CATextLayer, NSFont, CGFloat, CATextLayerTruncationMode)] = [
            (timer,  Self.timerFont,  0.75, .none),
        ]
        for (l, font, alpha, trunc) in texts {
            l.contentsScale = scale
            l.font = font
            l.fontSize = font.pointSize
            l.foregroundColor = NSColor.white.withAlphaComponent(alpha).cgColor
            l.opacity = 0
            l.truncationMode = trunc
            l.alignmentMode = .left
            root.addSublayer(l)
        }

        for t in [statusText, statusHot] {
            t.contentsScale = scale
            t.font = statusFont
            t.fontSize = statusFont.pointSize
            t.alignmentMode = .left
            t.truncationMode = .none
            t.opacity = 0
            root.addSublayer(t)
        }
        statusText.foregroundColor = NSColor.white.withAlphaComponent(0.55).cgColor
        statusHot.shadowOffset = .zero
        statusHot.shadowRadius = 4
        statusHot.shadowOpacity = 0.9
        statusMask.colors = [NSColor.clear.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
        statusMask.startPoint = CGPoint(x: 0, y: 0.5)
        statusMask.endPoint = CGPoint(x: 1, y: 0.5)
        statusMask.locations = [-0.5, -0.25, 0]
        statusHot.mask = statusMask

        icon.alphaValue = 0
        addSubview(icon)
        bubbleIcon.alphaValue = 0
        addSubview(bubbleIcon)
        for g in [glyph, bubbleGlyph] {
            g.alphaValue = 0
            addSubview(g)
        }

        card.alphaValue = 0
        card.isHidden = true
        addSubview(card)

    }

    // MARK: - Measuring

    private func textWidth(_ s: String, _ f: NSFont) -> CGFloat {
        s.isEmpty ? 0 : ceil((s as NSString).size(withAttributes: [.font: f]).width)
    }

    /// Always m:ss, like the Timer Live Activity — "0:53" never turns into "1:41".
    private func timeText(_ d: Display) -> String {
        let secs: Int
        if d.phase == .done { secs = d.elapsed }
        else if let s = d.startedAt { secs = max(0, Int(Date().timeIntervalSince(s))) }
        else { return "" }
        return String(format: "%d:%02d", secs / 60, secs % 60)
    }

    /// Width of one content slot: the icon on the left, the clock on the right.
    /// Sized for the clock's digit count ("0:00", then "00:00" past ten
    /// minutes) — the seconds tick without the capsule breathing, and a short
    /// turn does not pay for a width it never uses.
    private func slot(_ d: Display) -> CGFloat {
        let template = String(timeText(d).map { $0.isNumber ? "0" : $0 })
        return max(iconSize, textWidth(template.isEmpty ? "0:00" : template, Self.timerFont))
    }

    /// Like the iPhone's compact island: one icon left, one clock right, each
    /// wing exactly as wide as what it holds, hugging the notch. Everything
    /// else (state name, project, sessions) lives in the card.
    private func wings(_ d: Display, card: Bool) -> (left: CGFloat, right: CGFloat) {
        let edge = flare + padOuter + padInner
        var left  = d.phase == .idle ? 0 : edge + iconSize
        var right = d.phase == .idle ? 0 : edge + slot(d)
        // With the card open the plate is symmetric, so the card sits on the
        // notch's centre, and its body (inside the flares) must hold the card.
        if card {
            let w = max(left, right, (CardView.width + cardSide * 2 + flare * 2 - notchSize.width) / 2)
            left = w
            right = w
        }
        return (left, right)
    }

    private func width(_ d: Display) -> CGFloat {
        if isIsland { let w = islandWings(d); return w.left + w.right + shape.cutoutWidth }
        let w = wings(d, card: showCard)
        return notchSize.width + w.left + w.right
    }

    /// Ambient only: glow ramps up the longer a task runs.
    func intensity(for d: Display) -> CGFloat {
        guard ambient, d.phase != .idle, d.phase != .done, d.phase != .permission, d.phase != .question,
              let s = d.startedAt else { return 1 }
        let ramp = max(1, Config.shared.glowRampSeconds)
        let t = min(1, max(0, Date().timeIntervalSince(s) / ramp))
        return 1 + (Config.shared.glowMaxBoost - 1) * CGFloat(t)
    }

    /// Nothing changed but the clock: relayout only when it gains a digit.
    func tick() {
        if showCard { model.now = Date() }
        guard current.phase != .idle else { return }
        if isIsland { return }      // no clock on the island: the state is in words
        let widthChanged = abs(width(current) - lastWidth) > 0.5
        let boostChanged = abs(intensity(for: current) - lastBoost) > 0.03
        if widthChanged || boostChanged {
            render(current)
        } else {
            timer.string = timeText(current)
        }
    }

    // MARK: - Render

    private var lastBounds = CGRect.zero

    override func layout() {
        super.layout()
        guard bounds != lastBounds else { return }
        lastBounds = bounds
        canvas.frame = bounds
        render(current)
    }

    func render(_ d: Display) {
        defer { onCardVisibility?() }     // card animations run only while a card shows
        if isIsland { renderIsland(d); return }
        let prev = current
        current = d

        let cx = bounds.midX
        let topY = bounds.maxY
        let active = d.phase != .idle
        let showCard = self.showCard
        let open = active || showCard
        let rowH = notchSize.height
        var cardSize = CGSize.zero
        if showCard {
            card.isHidden = false
            cardSize = CGSize(width: CardView.width, height: ceil(model.height))
        }
        let h = rowH + (showCard ? cardTop + cardSize.height + cardBottom : 0)

        let notchLeft  = cx - notchSize.width / 2
        let notchRight = cx + notchSize.width / 2
        let wing = wings(d, card: showCard)
        let minX = notchLeft  - wing.left
        let maxX = notchRight + wing.right
        let w = maxX - minX
        lastWidth = w
        capsuleRect = CGRect(x: minX, y: topY - h, width: w, height: h)
        defer { wasCard = showCard }
        debugLog("render phase=\(d.phase) card=\(showCard) h=\(h) cardSize=\(cardSize) bounds=\(bounds) capsule=\(capsuleRect)")

        let path = notchPath(minX: minX, maxX: maxX, height: h,
                             flare: flare,
                             bottomRadius: showCard ? 22 : 10,
                             topY: topY)

        // ——— plate morph ———
        // Only when the target changed: re-adding a spring from the presentation
        // value on every tick restarts it with zero velocity and it creeps.
        if path != lastPath {
          lastPath = path
          if reduceMotion {
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.2)
            plate.path = path
            CATransaction.commit()
        } else {
            // State changes get the soft spring; hover expand/collapse a stiff
            // one — the user is waiting on it with the mouse in hand.
            let hoverToggle = showCard != wasCard
            let anim = CASpringAnimation(keyPath: "path")
            anim.damping = hoverToggle ? 34 : 22
            anim.stiffness = hoverToggle ? 520 : 240
            anim.mass = 1
            anim.duration = anim.settlingDuration
            anim.fromValue = plate.presentation()?.path ?? plate.path
            anim.toValue = path
            plate.add(anim, forKey: "path")
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            plate.path = path
            CATransaction.commit()
          }
        }

        // Idle: fade the plate out entirely. We draw slightly larger than the
        // physical notch, so leaving it visible would show a black lip.
        CATransaction.begin()
        CATransaction.setAnimationDuration(open ? 0.18 : 0.40)
        plate.opacity = open ? 1 : 0
        CATransaction.commit()

        renderAmbient(d, prev: prev, minX: minX, maxX: maxX, w: w, topY: topY, bottomY: topY - h, open: open)

        // ——— compact row ———
        let midY = topY - rowH / 2
        let slotW = slot(d)
        let iconLeft  = notchLeft - padInner - iconSize

        icon.show(phase: d.phase, color: d.accent)
        let iconFrame = CGRect(x: iconLeft, y: midY - iconSize / 2, width: iconSize, height: iconSize)
        if prev.phase == .idle || reduceMotion {
            icon.frame = iconFrame
            icon.alphaValue = active ? 1 : 0
        } else {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.34
                icon.animator().frame = iconFrame
                icon.animator().alphaValue = active ? 1 : 0
            }
        }

        let tt = timeText(d)

        CATransaction.begin()
        CATransaction.setAnimationDuration(reduceMotion ? 0 : 0.34)

        // Centred in its slot, mirroring the icon on the other side.
        timer.string = tt
        timer.alignmentMode = .center
        timer.frame = CGRect(x: notchRight + padInner, y: midY - 7, width: slotW, height: 14)
        timer.opacity = active ? 1 : 0

        CATransaction.commit()

        // ——— card: fades in once the plate has mostly grown, out at once ———
        if showCard {
            card.frame = CGRect(x: cx - cardSize.width / 2, y: topY - rowH - cardTop - cardHostHeight,
                                width: cardSize.width, height: cardHostHeight)
            if !wasCard {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = reduceMotion ? 0 : 0.2
                    card.animator().alphaValue = 1
                }
            } else {
                card.alphaValue = 1
            }
        } else if wasCard {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = reduceMotion ? 0 : 0.1
                card.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, !self.showCard else { return }
                    self.card.isHidden = true
                }
            })
        }
    }

    /// The card's content changed (new row, an answer clicked, usage moved).
    func cardChanged() {
        render(current)
    }

    // MARK: - Ambient (aurora) mode

    /// Overall strength of the ambient glow (opacity, breathing, beam, heartbeat).
    private let glowGain: CGFloat = 0.85

    private func renderAmbient(_ d: Display, prev: Display, minX: CGFloat, maxX: CGFloat,
                               w: CGFloat, topY: CGFloat, bottomY: CGFloat, open: Bool) {
        guard ambient, !reduceMotion else {
            for l in [halo, core, beam] {
                l.removeAllAnimations()
                l.opacity = 0
            }
            return
        }
        if halo.animation(forKey: "drift") == nil {
            drift(halo, dx: 2, period: 5.3, scalePeriod: 3.7, scaleTo: 1.06)
            drift(core, dx: 1.5, period: 3.1, scalePeriod: 4.9, scaleTo: 1.09)
        }

        let capsuleMid = (minX + maxX) / 2
        let boost = intensity(for: d)
        lastBoost = boost
        // The glow's centre sits on the screen's top edge, above the notch, and
        // spills down past the plate — light coming *out of* the notch rather
        // than a puddle under it.
        let plateH = topY - bottomY
        let haloH: CGFloat = plateH + 30 * (0.85 + 0.15 * boost)
        let coreH: CGFloat = plateH + 14 * (0.85 + 0.15 * boost)

        if prev.accent != d.accent {
            for l in [halo, core] {
                let t = CATransition()
                t.type = .fade
                t.duration = 0.45
                t.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                l.add(t, forKey: "recolor")
            }
        }

        let strong = (d.phase == .permission || d.phase == .question || d.phase == .error || d.phase == .failed)
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.42)
        // Narrower than the plate: with the centre on the top edge, anything
        // wider spilled out past the plate's sides along the menu bar.
        halo.frame = CGRect(x: capsuleMid - w * 0.43, y: topY - haloH, width: w * 0.86, height: haloH)
        halo.contents = auraImage(color: d.accent, flat: true)
        halo.opacity = open ? Float(min((strong ? 0.55 : 0.38) * boost * glowGain, 0.95)) : 0
        core.frame = CGRect(x: capsuleMid - w * 0.25, y: topY - coreH, width: w * 0.50, height: coreH)
        core.contents = auraImage(color: hueShift(d.accent, by: 18))
        core.opacity = open ? Float(min((strong ? 0.42 : 0.26) * boost * glowGain, 0.95)) : 0
        CATransaction.commit()

        applyBreathing(to: d.phase, boost: boost)

        let flowing = [.working, .tool, .streaming, .subagent, .compacting].contains(d.phase)
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.3)
        beam.frame = CGRect(x: capsuleMid - w * 0.4, y: bottomY - 2.2, width: w * 0.8, height: 1.8)
        beam.colors = [d.accent.withAlphaComponent(0).cgColor, d.accent.cgColor,
                       d.accent.withAlphaComponent(0).cgColor]
        beam.opacity = flowing ? Float(0.95 * glowGain) : 0
        CATransaction.commit()

        if flowing {
            if beam.animation(forKey: "sweep") == nil {
                let sweep = CABasicAnimation(keyPath: "locations")
                sweep.fromValue = [-0.45, -0.25, -0.05]
                sweep.toValue   = [1.05, 1.25, 1.45]
                sweep.duration = 1.9
                sweep.repeatCount = .infinity
                sweep.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                beam.add(sweep, forKey: "sweep")
            }
        } else {
            beam.removeAnimation(forKey: "sweep")
        }

        if d.phase == .done, prev.phase != .done {
            burst(at: CGPoint(x: capsuleMid, y: bottomY), color: d.accent)
        }
    }

    /// Organic drift: sideways wander + slight scale, periods coprime so the
    /// combined motion never visibly repeats.
    private func drift(_ layer: CALayer, dx: CGFloat, period: CFTimeInterval,
                       scalePeriod: CFTimeInterval, scaleTo: CGFloat) {
        let move = CABasicAnimation(keyPath: "transform.translation.x")
        move.fromValue = -dx
        move.toValue = dx
        move.duration = period
        move.autoreverses = true
        move.repeatCount = .infinity
        move.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(move, forKey: "drift")

        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 1.0
        grow.toValue = scaleTo
        grow.duration = scalePeriod
        grow.autoreverses = true
        grow.repeatCount = .infinity
        grow.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(grow, forKey: "wobble")
    }

    private func hueShift(_ c: NSColor, by deg: CGFloat) -> NSColor {
        guard let s = c.usingColorSpace(.sRGB) else { return c }
        var h: CGFloat = 0, sat: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        s.getHue(&h, saturation: &sat, brightness: &b, alpha: &a)
        return NSColor(hue: (h + deg / 360).truncatingRemainder(dividingBy: 1),
                       saturation: min(sat * 1.1, 1), brightness: min(b * 1.05, 1), alpha: a)
    }

    /// Two glow layers breathing out of phase; a heartbeat when it needs you.
    private func applyBreathing(to phase: Phase, boost: CGFloat) {
        func breathe(_ layer: CALayer, from: CGFloat, to: CGFloat,
                     duration: CFTimeInterval, offset: CFTimeInterval) {
            let a = CABasicAnimation(keyPath: "opacity")
            a.fromValue = min(from * boost * glowGain, 0.95)
            a.toValue   = min(to * boost * glowGain, 0.95)
            a.duration = duration
            a.autoreverses = true
            a.repeatCount = .infinity
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            a.timeOffset = offset
            layer.add(a, forKey: "breathe")
        }
        func heartbeat(_ layer: CALayer, base: CGFloat, peak: CGFloat) {
            let a = CAKeyframeAnimation(keyPath: "opacity")
            let (base, peak) = (base * glowGain, peak * glowGain)
            a.values =   [base, peak, base * 1.2, peak * 0.92, base, base]
            a.keyTimes = [0,    0.10, 0.20,       0.32,        0.45,  1]
            a.duration = 1.25
            a.repeatCount = .infinity
            a.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeOut), count: 5)
            layer.add(a, forKey: "breathe")
        }
        switch phase {
        case .working, .compacting:
            breathe(halo, from: 0.22, to: 0.50, duration: 1.5, offset: 0)
            breathe(core, from: 0.12, to: 0.34, duration: 1.1, offset: 0.55)
        case .streaming:
            breathe(halo, from: 0.26, to: 0.48, duration: 0.75, offset: 0)
            breathe(core, from: 0.16, to: 0.34, duration: 0.6, offset: 0.3)
        case .tool, .subagent:
            breathe(halo, from: 0.30, to: 0.46, duration: 0.9, offset: 0)
            breathe(core, from: 0.18, to: 0.34, duration: 0.7, offset: 0.35)
        case .permission, .question, .failed, .error:
            heartbeat(halo, base: 0.30, peak: 0.78)
            heartbeat(core, base: 0.20, peak: 0.62)
        case .done, .idle:
            halo.removeAnimation(forKey: "breathe")
            core.removeAnimation(forKey: "breathe")
        }
    }

    private func burst(at point: CGPoint, color: NSColor) {
        for (i, r) in [ripple, ripple2].enumerated() {
            let rad: CGFloat = 26
            r.path = CGPath(ellipseIn: CGRect(x: -rad, y: -rad, width: rad * 2, height: rad * 2), transform: nil)
            r.strokeColor = color.cgColor
            r.position = point
            r.bounds = CGRect(x: -rad, y: -rad, width: rad * 2, height: rad * 2)

            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 0.25
            scale.toValue = i == 0 ? 3.4 : 2.5
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = i == 0 ? 0.85 : 0.55
            fade.toValue = 0.0
            let thin = CABasicAnimation(keyPath: "lineWidth")
            thin.fromValue = i == 0 ? 3.0 : 2.0
            thin.toValue = 0.4

            let g = CAAnimationGroup()
            g.animations = [scale, fade, thin]
            g.duration = 0.95
            g.beginTime = CACurrentMediaTime() + Double(i) * 0.12
            g.timingFunction = CAMediaTimingFunction(name: .easeOut)
            g.fillMode = .backwards
            g.isRemovedOnCompletion = true
            r.add(g, forKey: "burst")
        }
        for l in [halo, core] {
            let flash = CAKeyframeAnimation(keyPath: "opacity")
            flash.values = [l.opacity, min(l.opacity * 2.4, 0.95), l.opacity]
            flash.keyTimes = [0, 0.12, 1]
            flash.duration = 0.9
            flash.timingFunctions = [CAMediaTimingFunction(name: .easeOut),
                                     CAMediaTimingFunction(name: .easeInEaseOut)]
            l.add(flash, forKey: "flash")
        }
    }

    private var auraCache: [String: CGImage] = [:]

    /// Soft-edged radial gradient in a fixed bitmap, faded to zero exactly at
    /// the bitmap's edge, then stretched into whatever ellipse is needed.
    /// `flat`: across the width the glow stays even and only softens near the
    /// sides (a super-Gaussian), so the light under a small capsule fills most
    /// of its width instead of being one bright spot in the middle.
    private func auraImage(color: NSColor, flat: Bool = false) -> CGImage? {
        let key = color.description + (flat ? "|flat" : "")
        if let cached = auraCache[key] { return cached }
        // Drawn pixel by pixel instead of with CGGradient: a few colour stops
        // in an 8-bit bitmap, stretched and then faded by layer opacity, left
        // visible rings. Here the falloff is a smooth Gaussian with no kink,
        // the bitmap is larger, and ±½ LSB of noise dithers what banding the
        // 8-bit quantisation would still leave.
        let w = 512, h = 256
        let c = color.usingColorSpace(.sRGB) ?? color
        let (r, g, b) = (Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent))
        let k = 3.2, floorV = exp(-k)
        var px = [UInt8](repeating: 0, count: w * h * 4)
        var rng = SystemRandomNumberGenerator()
        for y in 0..<h {                         // row 0 is the top: the glow's centre
            let dy = Double(y) / Double(h)
            for x in 0..<w {
                let dx = (Double(x) + 0.5 - Double(w) / 2) / (Double(w) / 2)
                let a: Double
                if flat {
                    let fx = exp(-pow(abs(dx) / 0.78, 6))           // flat top, soft sides
                    let fy = (exp(-k * dy * dy) - floorV) / (1 - floorV)
                    a = max(0, fx * fy * (1 - pow(abs(dx), 12)))     // exactly 0 at the sides
                } else {
                    let d2 = dx * dx + dy * dy
                    a = d2 >= 1 ? 0 : (exp(-k * d2) - floorV) / (1 - floorV)
                }
                let i = (y * w + x) * 4
                func q(_ v: Double) -> UInt8 {
                    let n = Double(Int(rng.next() % 1024)) / 1024 - 0.5
                    return UInt8(max(0, min(255, (v * 255 + n).rounded())))
                }
                guard a > 0 else { continue }
                px[i]     = q(r * a)                // premultiplied
                px[i + 1] = q(g * a)
                px[i + 2] = q(b * a)
                px[i + 3] = q(a)
            }
        }
        guard let provider = CGDataProvider(data: Data(px) as CFData) else { return nil }
        let img = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                          provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        if let img { auraCache[key] = img }
        return img
    }

    // MARK: - Dynamic Island layout

    /// Content ↔ the pill's round end, as macOS places its Now Playing art
    /// and waveform (11.5 pt in a 33 pt pill).
    private var islandEnd: CGFloat { shape.pillHeight * 11.5 / 33 }
    /// Room between content and the camera cutout. macOS keeps ~7.5 pt; the
    /// hardware pill's round ends also draw over the cutout's square box, so
    /// 1 pt let it bite into the clock's first digit.
    private var islandPad: CGFloat { 6 * shape.k }

    /// Each wing as wide as what it holds, content hugging the cutout: the dot
    /// matrix on the left (round end concentric with it), the state word on
    /// the right. No shared width — matching them left dead black beside the
    /// matrix.
    private func islandWings(_ d: Display) -> (left: CGFloat, right: CGFloat) {
        let h = shape.pillHeight
        let left = islandPad + glyphSide + (h - glyphSide) / 2
        let right = islandPad + textWidth(d.labelEN, statusFont) + 2 + islandEnd
        return (left, right)
    }
    /// The dot matrix's side.
    private var glyphSide: CGFloat { 20 * shape.k }

    /// Spring the layer to `path` — only when the target moved, see render().
    private func morph(_ layer: CAShapeLayer, to path: CGPath, from: CGPath? = nil, soft: Bool) {
        if reduceMotion {
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.2)
            layer.path = path
            CATransaction.commit()
            return
        }
        let anim = CASpringAnimation(keyPath: "path")
        anim.damping = soft ? 22 : 34
        anim.stiffness = soft ? 240 : 520
        anim.mass = 1
        anim.duration = anim.settlingDuration
        anim.fromValue = from ?? layer.presentation()?.path ?? layer.path
        anim.toValue = path
        layer.add(anim, forKey: "path")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.path = path
        CATransaction.commit()
    }

    /// The keyline: macOS's own island border (2.5 pt, white 22 %), breathing
    /// in brightness when `ambient` is on — slow while it works, a heartbeat
    /// when it needs you, one flash when done. `keylineTint: "state"` tints it.
    private func renderKeyline(_ k: CAShapeLayer, phase: Phase, color: NSColor, on: Bool) {
        let cfg = Config.shared
        let base = cfg.keylineAlpha
        let hue: NSColor = cfg.keylineTint == "state" && phase != .idle ? color : .white
        func ink(_ a: CGFloat) -> CGColor {
            hue == .white ? NSColor(white: 1, alpha: min(1, a)).cgColor
                          : hue.withAlphaComponent(min(1, a * 3)).cgColor
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        k.lineWidth = keylineWidth * 2
        CATransaction.commit()

        let breathing = on && ambient && phase != .idle && !reduceMotion
        // Working, tool, streaming… are one rhythm: flipping between them every
        // few seconds must not restart it.
        let family: String
        switch phase {
        case .permission, .question, .failed, .error: family = "alert"
        case .done:                                   family = "done"
        case .idle:                                   family = "idle"
        default:                                      family = "work"
        }
        let key = "\(family)|\(hue.description)|\(on)|\(breathing)|\(base)"
        guard k.value(forKey: "klKey") as? String != key else { return }
        k.setValue(key, forKey: "klKey")
        k.removeAnimation(forKey: "breathe")
        CATransaction.begin()
        CATransaction.setAnimationDuration(on ? 0.25 : 0.35)
        k.strokeColor = ink(base)
        k.opacity = on ? 1 : 0
        CATransaction.commit()
        guard breathing else { return }

        let a = CAKeyframeAnimation(keyPath: "strokeColor")
        switch family {
        case "alert":
            a.values = [base, base * 2.6, base * 1.2, base * 2.4, base, base].map(ink)
            a.keyTimes = [0, 0.10, 0.20, 0.32, 0.45, 1]
            a.duration = 1.25
            a.repeatCount = .infinity
        case "done":
            a.values = [base, base * 2.6, base].map(ink)
            a.keyTimes = [0, 0.15, 1]
            a.duration = 0.9
        default:
            // Dim → bright → dim, easing at both ends like a breath.
            a.values = [base * 0.5, base * 1.7, base * 0.5].map(ink)
            a.keyTimes = [0, 0.5, 1]
            a.duration = 3.2
            a.repeatCount = .infinity
            a.timingFunctions = [CAMediaTimingFunction(name: .easeInEaseOut),
                                 CAMediaTimingFunction(name: .easeInEaseOut)]
        }
        // On one shared clock: re-adding it later picks up mid-breath where
        // it would have been, instead of jumping back to the start.
        if a.repeatCount > 0 {
            let now = CACurrentMediaTime()
            a.beginTime = now - now.truncatingRemainder(dividingBy: a.duration)
            a.fillMode = .backwards
        }
        k.add(a, forKey: "breathe")
    }

    /// The state in words, right-aligned against the pill's end.
    private func renderStatus(_ d: Display, left: CGFloat, midY: CGFloat, on: Bool) {
        let text = d.labelEN          // English, like the "Thinking" badge
        let tw = textWidth(text, statusFont) + 2
        let frame = CGRect(x: left, y: midY - 8.5 * shape.k, width: tw, height: 17 * shape.k)
        let h = d.accent.usingColorSpace(.sRGB) ?? d.accent
        let hot = NSColor(srgbRed: h.redComponent + (1 - h.redComponent) * 0.55,
                          green: h.greenComponent + (1 - h.greenComponent) * 0.55,
                          blue: h.blueComponent + (1 - h.blueComponent) * 0.55, alpha: 1)
        let attention = [.permission, .question, .failed, .error].contains(d.phase)
        let still = d.phase == .done
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for t in [statusText, statusHot] {
            t.string = text
            t.frame = frame
        }
        statusMask.frame = statusHot.bounds
        statusHot.foregroundColor = hot.cgColor
        statusHot.shadowColor = h.cgColor
        CATransaction.commit()
        CATransaction.begin()
        CATransaction.setAnimationDuration(reduceMotion ? 0 : 0.25)
        statusText.opacity = on ? 1 : 0
        statusHot.opacity = on ? 1 : 0
        CATransaction.commit()

        let mode = !on ? "off" : attention ? "alert" : still ? "still" : "sweep"
        let key = "\(mode)|\(hot.description)|\(reduceMotion)"
        guard statusHot.value(forKey: "stKey") as? String != key else { return }
        statusHot.setValue(key, forKey: "stKey")
        statusMask.removeAllAnimations()
        statusHot.removeAnimation(forKey: "pulse")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Whole word lit for alerts and "done"; just the band otherwise.
        statusMask.locations = (mode == "alert" || mode == "still") ? [0, 0.5, 1] : [-0.5, -0.25, 0]
        statusMask.colors = (mode == "alert" || mode == "still")
            ? [NSColor.black.cgColor, NSColor.black.cgColor, NSColor.black.cgColor]
            : [NSColor.clear.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
        CATransaction.commit()
        guard on, !reduceMotion else { return }
        let now = CACurrentMediaTime()
        if mode == "sweep" {
            let a = CABasicAnimation(keyPath: "locations")
            a.fromValue = [-0.5, -0.25, 0]
            a.toValue = [1.0, 1.25, 1.5]
            a.duration = 1.9
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            a.repeatCount = .infinity
            a.beginTime = now - now.truncatingRemainder(dividingBy: a.duration)
            a.fillMode = .backwards
            statusMask.add(a, forKey: "sweep")
        } else if mode == "alert" {
            let a = CABasicAnimation(keyPath: "opacity")
            a.fromValue = 1
            a.toValue = 0.25
            a.duration = 0.6
            a.autoreverses = true
            a.repeatCount = .infinity
            a.beginTime = now - now.truncatingRemainder(dividingBy: 1.2)
            a.fillMode = .backwards
            statusHot.add(a, forKey: "pulse")
        }
    }

    private func renderIsland(_ d: Display) {
        let prev = current
        current = d
        defer { wasCard = showCard }

        let cx = bounds.midX
        let topY = bounds.maxY
        let h = shape.pillHeight
        let pillTop = topY - shape.pillTop              // the pill floats this far below the edge
        let midY = pillTop - h / 2
        let active = d.phase != .idle
        let showCard = self.showCard
        let ours = systemSpan == nil                     // the attached pill is ours to draw
        let cam = shape.cutoutWidth
        let wing = islandWings(d)
        let slotW = max(iconSize, slot(d))
        lastWidth = width(d)

        var cardSize = CGSize.zero
        if showCard {
            card.isHidden = false
            cardSize = CGSize(width: CardView.width, height: ceil(model.height))
        }

        // ——— the detached circle (HIG "minimal") ———
        // Mine, beside the system's pill — or my second session, beside mine.
        var bubbleExists = false
        var bPhase = Phase.idle, bColor = NSColor.white, bAgent = "claude"
        var anchor: CGFloat = cx
        if let sys = systemSpan, active {
            bubbleExists = true; bubbleIsPrimary = true
            bPhase = d.phase; bColor = d.accent; bAgent = d.agent; anchor = sys.upperBound
        } else if ours, active, d.second != .idle {
            bubbleExists = true; bubbleIsPrimary = false
            bPhase = d.second; bColor = d.secondAccent; bAgent = d.secondAgent
            anchor = cx + cam / 2 + wing.right
        }
        if !bubbleExists { hoverOnBubble = false }
        syncFocus()
        let gap: CGFloat = 6 * shape.k
        let bRect = CGRect(x: anchor + gap, y: pillTop - h, width: h, height: h)

        // Where the card grows from. One session: the pill itself expands, as
        // on iPhone. Two (pill + circle): neither expands — that would cover
        // the circle the mouse is heading for — a card drops under whichever
        // shape the mouse is on, and slides across when it moves to the other.
        let sheetCard = showCard && (!ours || (bubbleExists && model.asks.isEmpty))
        let pillCard = showCard && !sheetCard

        // ——— plate: the attached pill, or the card it grows into ———
        let plateRect: CGRect
        let radius: CGFloat
        let plateOn: Bool
        let rowOn: Bool                    // icon + clock either side of the camera
        var cardTopY: CGFloat = 0
        let cardW = CardView.width + cardSide * 2
        if pillCard {
            // Expanded, iPhone style: the pill grows into the card and the
            // compact row stays where it was, either side of the camera.
            let hh = h + cardTop + cardSize.height + cardBottom
            plateRect = CGRect(x: cx - cardW / 2, y: pillTop - hh, width: cardW, height: hh)
            cardTopY = pillTop - h - cardTop
            radius = 28                     // concentric with the card's tiles (9 + ~20 inset)
            plateOn = true
            rowOn = active
        } else {
            // Idle: collapsed onto the camera, so it grows out of it.
            plateRect = active
                ? CGRect(x: cx - cam / 2 - wing.left, y: pillTop - h, width: wing.left + cam + wing.right, height: h)
                : CGRect(x: cx - cam / 2, y: pillTop - h, width: cam, height: h)
            radius = h / 2
            plateOn = active && ours
            rowOn = plateOn
        }
        pillRect = plateOn ? plateRect : (ours ? CGRect(x: cx - cam / 2, y: pillTop - h, width: cam, height: h) : .zero)

        let path = roundedPath(plateRect, radius: radius)
        if path != lastPath {
            lastPath = path
            morph(plate, to: path, soft: showCard == wasCard)
            morph(keyline, to: path, soft: showCard == wasCard)
        }
        CATransaction.begin()
        CATransaction.setAnimationDuration(plateOn ? 0.18 : 0.40)
        plate.opacity = plateOn ? 1 : 0
        CATransaction.commit()

        // ——— the circle ———
        let bubbleOn = bubbleExists && !pillCard      // a pill-wide card would cover it
        let wasBubble = bubbleRect != .zero
        if bubbleOn {
            let bPath = roundedPath(bRect, radius: h / 2)
            if !wasBubble {
                // Buds off the pill's end, like a second activity on iPhone.
                let seed = CGRect(x: anchor - h * 0.3, y: midY - h * 0.3, width: h * 0.6, height: h * 0.6)
                morph(bubble, to: bPath, from: roundedPath(seed, radius: h * 0.3), soft: true)
                morph(bubbleKeyline, to: bPath, from: roundedPath(seed, radius: h * 0.3), soft: true)
            } else if bubble.path != bPath {
                morph(bubble, to: bPath, soft: true)
                morph(bubbleKeyline, to: bPath, soft: true)
            }
        }
        bubbleRect = bubbleOn ? bRect : .zero
        CATransaction.begin()
        CATransaction.setAnimationDuration(bubbleOn ? 0.18 : 0.3)
        bubble.opacity = bubbleOn ? 1 : 0
        CATransaction.commit()

        let bUsesGlyph = AgentGlyph.supports(bAgent)
        if bUsesGlyph { bubbleGlyph.show(phase: bPhase, tint: bColor, agent: bAgent) } else { bubbleIcon.show(phase: bPhase, color: bColor) }
        let gs: CGFloat = glyphSide
        bubbleIcon.frame = CGRect(x: bRect.midX - iconSize / 2, y: bRect.midY - iconSize / 2,
                                  width: iconSize, height: iconSize)
        bubbleGlyph.frame = CGRect(x: bRect.midX - gs / 2, y: bRect.midY - gs / 2, width: gs, height: gs)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = reduceMotion ? 0 : (bubbleOn ? 0.3 : 0.15)
            bubbleIcon.animator().alphaValue = bubbleOn && !bUsesGlyph ? 1 : 0
            bubbleGlyph.animator().alphaValue = bubbleOn && bUsesGlyph ? 1 : 0
        }

        // ——— the card dropped from the circle ———
        var sheetRect = CGRect.zero
        if sheetCard {
            let hh = cardBottom + cardSize.height + cardBottom
            let top = pillTop - h - gap
            let underBubble = bubbleOn && (hoverOnBubble || !ours)
            let centreX = underBubble ? bRect.midX : cx
            let x = min(max(centreX - cardW / 2, bounds.minX + 4), bounds.maxX - cardW - 4)
            sheetRect = CGRect(x: x, y: top - hh, width: cardW, height: hh)
            cardTopY = top - cardBottom
            let sPath = roundedPath(sheetRect, radius: 28)
            if sheet.opacity == 0 {
                // Unfolds out of the circle.
                let from = roundedPath(underBubble ? bRect : pillRect, radius: h / 2)
                morph(sheet, to: sPath, from: from, soft: false)
                morph(sheetKeyline, to: sPath, from: from, soft: false)
            } else if sheet.path != sPath {
                morph(sheet, to: sPath, soft: false)
                morph(sheetKeyline, to: sPath, soft: false)
            }
        }
        CATransaction.begin()
        CATransaction.setAnimationDuration(sheetCard ? 0.12 : 0.25)
        sheet.opacity = sheetCard ? 1 : 0
        CATransaction.commit()

        // Hover / click area. Never over the system's pill: its clicks are its own.
        var hit = pillRect
        for r in [bubbleRect, sheetRect] where r != .zero { hit = hit == .zero ? r : hit.union(r) }
        capsuleRect = hit
        let cardX = sheetCard ? sheetRect.midX : cx

        for l in [halo, core, beam] { l.removeAllAnimations(); l.opacity = 0 }
        renderKeyline(keyline, phase: d.phase, color: d.accent, on: plateOn)
        renderKeyline(bubbleKeyline, phase: bPhase, color: bColor, on: bubbleOn)
        renderKeyline(sheetKeyline, phase: bubbleIsPrimary || !ours ? d.phase : d.second,
                      color: bubbleIsPrimary || !ours ? d.accent : d.secondAccent, on: sheetCard)

        // ——— compact row, placed like macOS's own: leading mark 11.5 pt in from
        // the left end, the clock flush 11.5 pt in from the right end ———
        _ = slotW
        let camL = cx - cam / 2, camR = cx + cam / 2
        let usesGlyph = AgentGlyph.supports(d.agent)
        if usesGlyph { glyph.show(phase: d.phase, tint: d.accent, agent: d.agent) } else { icon.show(phase: d.phase, color: d.accent) }
        let iconFrame = CGRect(x: camL - islandPad - (glyphSide + iconSize) / 2, y: midY - iconSize / 2,
                               width: iconSize, height: iconSize)
        let glyphFrame = CGRect(x: camL - islandPad - glyphSide, y: midY - glyphSide / 2,
                                width: glyphSide, height: glyphSide)
        let iconOn = rowOn && !usesGlyph, glyphOn = rowOn && usesGlyph
        if prev.phase == .idle || reduceMotion {
            icon.frame = iconFrame
            glyph.frame = glyphFrame
            icon.alphaValue = iconOn ? 1 : 0
            glyph.alphaValue = glyphOn ? 1 : 0
        } else {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.34
                icon.animator().frame = iconFrame
                glyph.animator().frame = glyphFrame
                icon.animator().alphaValue = iconOn ? 1 : 0
                glyph.animator().alphaValue = glyphOn ? 1 : 0
            }
        }
        timer.opacity = 0
        renderStatus(d, left: camR + islandPad, midY: midY, on: rowOn)

        // ——— card ———
        if showCard {
            card.frame = CGRect(x: cardX - cardSize.width / 2, y: cardTopY - cardHostHeight,
                                width: cardSize.width, height: cardHostHeight)
            if !wasCard {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = reduceMotion ? 0 : 0.2
                    card.animator().alphaValue = 1
                }
            } else {
                card.alphaValue = 1
            }
        } else if wasCard {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = reduceMotion ? 0 : 0.1
                card.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, !self.showCard else { return }
                    self.card.isHidden = true
                }
            })
        }
    }
}
