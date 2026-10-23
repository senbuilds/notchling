import QuartzCore

/// The plate: top corners flare outward into the screen's top edge, bottom
/// corners curve inward. Every corner is a *continuous-curvature* corner (the
/// "squircle" Apple uses for icons and the Dynamic Island): curvature eases in
/// from the straight edge instead of jumping to a circular arc, which is what
/// made the old quadratic corners look stiff.
///
/// `flare` is how far the top flare reaches out sideways (and down);
/// `bottomRadius` is the nominal radius of the bottom corners. Both are clamped
/// to what the size allows. The path always has the same elements in the same
/// order, so CASpringAnimation can morph between any two of them.
func notchPath(minX: CGFloat, maxX: CGFloat, height h: CGFloat,
               flare: CGFloat, bottomRadius: CGFloat, topY: CGFloat) -> CGPath {
    let p = CGMutablePath()
    let top = topY, bottom = topY - h
    let w = maxX - minX

    // A continuous corner reaches k·r along each edge.
    let k: CGFloat = 1.52866483
    let e  = max(0, min(flare, h / 2, w / 4))                    // flare extent
    let rf = e / k
    let rb = max(0, min(bottomRadius, (h - e) / k, (w - 2 * e) / (2 * k)))

    p.move(to: CGPoint(x: minX, y: top))
    corner(p, at: CGPoint(x: minX + e, y: top), in: (1, 0), out: (0, -1), r: rf)      // top-left flare
    corner(p, at: CGPoint(x: minX + e, y: bottom), in: (0, -1), out: (1, 0), r: rb)   // bottom-left
    corner(p, at: CGPoint(x: maxX - e, y: bottom), in: (1, 0), out: (0, 1), r: rb)    // bottom-right
    corner(p, at: CGPoint(x: maxX - e, y: top), in: (0, 1), out: (1, 0), r: rf)       // top-right flare
    p.addLine(to: CGPoint(x: maxX, y: top))
    p.closeSubpath()
    return p
}

/// One continuous-curvature corner at `c`: arrives travelling along `u`,
/// leaves along `v`. Coefficients are the well-known fit of iOS's
/// `cornerCurve = .continuous`, in units of the radius.
private func corner(_ p: CGMutablePath, at c: CGPoint,
                    in u: (CGFloat, CGFloat), out v: (CGFloat, CGFloat), r: CGFloat) {
    // a: distance before the corner along the incoming edge; b: after it along the outgoing one
    func pt(_ a: CGFloat, _ b: CGFloat) -> CGPoint {
        CGPoint(x: c.x - u.0 * a * r + v.0 * b * r, y: c.y - u.1 * a * r + v.1 * b * r)
    }
    p.addLine(to: pt(1.52866483, 0))
    p.addCurve(to: pt(0.63149399, 0.07491100), control1: pt(1.08849323, 0), control2: pt(0.86840689, 0))
    p.addCurve(to: pt(0.07491100, 0.63149399), control1: pt(0.37282392, 0.16992497), control2: pt(0.16992497, 0.37282392))
    p.addCurve(to: pt(0, 1.52866483), control1: pt(0, 0.86840689), control2: pt(0, 1.08849323))
}
