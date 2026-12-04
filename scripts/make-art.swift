// Draws Notchling's pixel art with the same rules as the app's dot matrix
// (round dots, dim = 15 % of the hue, hot dots run toward white with bloom):
//
//   Resources/AppIcon.png      1024² app icon (packaged into AppIcon.icns)
//   docs/media/island.png      README hero: the island pill on a dot grid
//
//   swift scripts/make-art.swift

import AppKit

let amber = NSColor(srgbRed: 1.0, green: 172 / 255, blue: 38 / 255, alpha: 1)
let teal  = NSColor(srgbRed: 64 / 255, green: 200 / 255, blue: 224 / 255, alpha: 1)
let claudeOrange = NSColor(srgbRed: 215 / 255, green: 119 / 255, blue: 87 / 255, alpha: 1)
let grokSilver   = NSColor(srgbRed: 222 / 255, green: 226 / 255, blue: 234 / 255, alpha: 1)

/// level 0 = unlit, 1 = the hue, up to 2 = toward white.
func ink(_ h: NSColor, _ level: CGFloat) -> NSColor {
    let c = h.usingColorSpace(.sRGB)!
    if level <= 1 {
        let k = 0.15 + 0.85 * max(0, level)
        return NSColor(srgbRed: c.redComponent * k, green: c.greenComponent * k, blue: c.blueComponent * k, alpha: 1)
    }
    let w = min(1, level - 1) * 0.8
    return NSColor(srgbRed: c.redComponent + (1 - c.redComponent) * w,
                   green: c.greenComponent + (1 - c.greenComponent) * w,
                   blue: c.blueComponent + (1 - c.blueComponent) * w, alpha: 1)
}

func dot(_ ctx: CGContext, _ center: CGPoint, _ r: CGFloat, _ hue: NSColor, _ level: CGFloat) {
    ctx.saveGState()
    if level > 0.55 {
        ctx.setShadow(offset: .zero, blur: r * 2.6 * min(1.6, level), color: hue.withAlphaComponent(min(1, level * 0.6)).cgColor)
    }
    ctx.setFillColor(ink(hue, level).cgColor)
    ctx.fillEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
    ctx.restoreGState()
}

/// A dot matrix cut to a disc. `level(row, col, dist)` gives each dot's brightness.
func disc(_ ctx: CGContext, center: CGPoint, side: CGFloat, n: Int, hue: NSColor,
          level: (Int, Int, Double) -> CGFloat) {
    let pitch = side / CGFloat(n)
    let r = pitch * 0.43
    let mid = Double(n - 1) / 2
    for row in 0..<n {
        for col in 0..<n {
            let dr = Double(row) - mid, dc = Double(col) - mid
            let d = (dr * dr + dc * dc).squareRoot()
            guard d <= mid + 0.2 else { continue }
            let p = CGPoint(x: center.x - side / 2 + (CGFloat(col) + 0.5) * pitch,
                            y: center.y + side / 2 - (CGFloat(row) + 0.5) * pitch)
            dot(ctx, p, r, hue, level(row, col, d))
        }
    }
}

func bitmap(_ rows: [String]) -> Set<Int> {
    var s = Set<Int>()
    for (r, row) in rows.enumerated() { for (c, ch) in row.enumerated() where ch == "#" { s.insert(r * 7 + c) } }
    return s
}
let claudeMark = bitmap(["...#...", ".#.#.#.", "..###..", "#######", "..###..", ".#.#.#.", "...#..."])
let grokMark   = bitmap(["..###..", ".#...#.", "#......", "#..###.", "#....#.", ".#...#.", "..###.."])

func render(_ w: Int, _ h: Int, to path: String, _ draw: (CGContext) -> Void) {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    draw(ctx)
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    print("✓", path, "\(w)×\(h)")
}

// MARK: - App icon

render(1024, 1024, to: "Resources/AppIcon.png") { ctx in
    // macOS icon grid: 824² rounded square, 100 px margin, soft drop shadow.
    let box = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: box, cornerWidth: 186, cornerHeight: 186, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: NSColor.black.withAlphaComponent(0.45).cgColor)
    ctx.addPath(shape); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    let bg = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                        colors: [NSColor(white: 0.13, alpha: 1).cgColor, NSColor(white: 0.03, alpha: 1).cgColor] as CFArray,
                        locations: [0, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    // A frozen frame of the "thinking" ripple: hot core, a bright ring, dim rim.
    disc(ctx, center: CGPoint(x: 512, y: 512), side: 640, n: 11, hue: amber) { _, _, d in
        if d < 0.6 { return 2.0 }
        if d < 1.6 { return 1.45 }
        let ring = exp(-pow((d - 3.2) / 0.75, 2))
        return 0.08 + 0.95 * ring
    }
    // Hairline rim, like the island's keyline.
    ctx.addPath(CGPath(roundedRect: box.insetBy(dx: 1.5, dy: 1.5), cornerWidth: 185, cornerHeight: 185, transform: nil))
    ctx.setStrokeColor(NSColor(white: 1, alpha: 0.10).cgColor); ctx.setLineWidth(3); ctx.strokePath()
    ctx.restoreGState()
}

// MARK: - README hero

render(1600, 520, to: "docs/media/island.png") { ctx in
    ctx.setFillColor(NSColor(white: 0.075, alpha: 1).cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: 1600, height: 520))
    // Faint dot grid backdrop.
    ctx.setFillColor(NSColor(white: 1, alpha: 0.07).cgColor)
    for x in stride(from: 20, to: 1600, by: 28) {
        for y in stride(from: 14, to: 520, by: 28) {
            ctx.fillEllipse(in: CGRect(x: CGFloat(x) - 1.6, y: CGFloat(y) - 1.6, width: 3.2, height: 3.2))
        }
    }
    let s: CGFloat = 4                               // 1 pt = 4 px
    let h = 33 * s, cam = 59 * s
    let cy: CGFloat = 260
    let font = NSFont.systemFont(ofSize: 12.5 * s, weight: .semibold)
    let word = "Thinking"
    let tw = (word as NSString).size(withAttributes: [.font: font]).width
    let left = (6 + 20 + 6.5) * s, right = 6 * s + tw + 2 * s + 11.5 * s
    // Centre the pill and the circle beside it as one group.
    let group = left + cam + right + 6 * s + h
    let cx = (1600 - group) / 2 + left + cam / 2
    let pill = CGRect(x: cx - cam / 2 - left, y: cy - h / 2, width: left + cam + right, height: h)
    func capsule(_ r: CGRect) {
        let p = CGPath(roundedRect: r, cornerWidth: r.height / 2, cornerHeight: r.height / 2, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 40, color: NSColor.black.withAlphaComponent(0.7).cgColor)
        ctx.addPath(p); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(CGPath(roundedRect: r.insetBy(dx: -0.5 * s, dy: -0.5 * s), cornerWidth: r.height / 2 + 0.5 * s,
                           cornerHeight: r.height / 2 + 0.5 * s, transform: nil))
        ctx.setStrokeColor(NSColor(white: 1, alpha: 0.16).cgColor); ctx.setLineWidth(1 * s); ctx.strokePath()
    }
    capsule(pill)
    // The camera sits behind black glass: just the faint lens.
    ctx.setFillColor(NSColor(srgbRed: 0.045, green: 0.05, blue: 0.085, alpha: 1).cgColor)
    ctx.fillEllipse(in: CGRect(x: cx + 12 * s, y: cy - 3.5 * s, width: 7 * s, height: 7 * s))

    // Claude's mark, thinking: the ripple caught passing through it.
    let markSide = 20 * s
    let markCenter = CGPoint(x: cx - cam / 2 - 6 * s - markSide / 2, y: cy)
    disc(ctx, center: markCenter, side: markSide, n: 7, hue: claudeOrange) { r, c, d in
        guard claudeMark.contains(r * 7 + c) else { return 0 }
        let wave = exp(-pow((d - 1.4) / 0.7, 2))
        return 0.5 + 1.45 * wave + (d < 0.5 ? 0.8 : 0)
    }

    // "Thinking", grey with a warm band of light partway through it.
    let textOrigin = CGPoint(x: cx + cam / 2 + 6 * s, y: cy - font.capHeight / 2 - 1.5 * s)
    (word as NSString).draw(at: textOrigin, withAttributes: [.font: font, .foregroundColor: NSColor(white: 1, alpha: 0.55)])
    let lit = CGRect(x: textOrigin.x - 8 * s, y: textOrigin.y - 8 * s, width: tw + 16 * s, height: 30 * s)
    ctx.saveGState()
    let band = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                          colors: [NSColor.clear.cgColor, NSColor.white.cgColor, NSColor.clear.cgColor] as CFArray,
                          locations: [0, 0.5, 1])!
    ctx.beginTransparencyLayer(in: lit, auxiliaryInfo: nil)
    ctx.setShadow(offset: .zero, blur: 6 * s, color: claudeOrange.withAlphaComponent(0.9).cgColor)
    (word as NSString).draw(at: textOrigin, withAttributes: [.font: font, .foregroundColor: ink(claudeOrange, 1.55)])
    ctx.setShadow(offset: .zero, blur: 0, color: nil)   // the mask must not cast a glow of its own
    ctx.setBlendMode(.destinationIn)
    // Extend both ends: outside the band the lit copy must be cleared too.
    ctx.drawLinearGradient(band, start: CGPoint(x: textOrigin.x + tw * 0.3, y: 0),
                           end: CGPoint(x: textOrigin.x + tw * 0.95, y: 0),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    ctx.endTransparencyLayer()
    ctx.restoreGState()

    // A second agent waits beside it: Grok, running.
    let bubble = CGRect(x: pill.maxX + 6 * s, y: cy - h / 2, width: h, height: h)
    capsule(bubble)
    disc(ctx, center: CGPoint(x: bubble.midX, y: bubble.midY), side: markSide, n: 7, hue: grokSilver) { r, c, _ in
        guard grokMark.contains(r * 7 + c) else { return 0 }
        return [3, 13, 23, 24, 25, 39].contains(r * 7 + c) ? 1.8 : 1.0
    }
}
