// Screens with a Dynamic-Island camera cutout (MacBook Pro, late 2026 on).
//
// Three kinds of screen, told apart from the public safe-area API alone:
//   notch   the classic camera housing, ~185 pt wide, glued to the top edge
//   island  a narrow cutout (~60 pt here) with a floating pill drawn around it;
//           macOS draws its own pill there for Live Activities (Now Playing,
//           iPhone activities), on top of every window
//   none    external displays: a small pill in the middle of the menu bar
//
// On an island screen Notchling follows Apple's HIG for the Dynamic Island
// (Live Activities, "Compact / Minimal / Expanded"):
//   • the most important activity owns the attached pill around the camera,
//     compact: one leading element, one trailing, hugging the camera;
//   • the next one is a detached circle beside it, minimal (36.67–45 pt);
//   • when macOS is already showing its own activity there, that one keeps the
//     centre and Notchling steps aside into the circle.
// Sizes come from the HIG's iOS table, which it says to use on macOS too.

import AppKit
import ImageIO
@preconcurrency import ScreenCaptureKit

enum CutoutKind { case notch, island, none }

struct ScreenShape {
    var kind: CutoutKind
    /// Width of the area the system keeps clear around the camera (pt).
    var cutoutWidth: CGFloat
    /// Height of that area = menu bar height on cutout screens (pt).
    var safeTop: CGFloat

    /// Classic notches are ~185 pt wide (14"/16" 2021–2025); the island cutout
    /// is ~60 pt. Anything under 120 pt is treated as an island.
    static let islandMaxWidth: CGFloat = 120

    /// Same box as macOS's own island pill: 6.5 pt below the top edge, 0.5 pt
    /// above the menu bar's bottom — 33 pt on this Mac (pixel-measured).
    /// Island sizes were measured at a 40 pt menu bar (default scaling).
    /// Under "Larger Text" / "More Space" scaling the system's pill keeps its
    /// physical size, so it changes in points — scale with the menu bar.
    var k: CGFloat { safeTop / 40 }
    @MainActor var pillTop: CGFloat { Config.shared.islandTopGap * k }
    @MainActor var pillHeight: CGFloat {
        if let h = Config.shared.islandHeight { return h }
        return max(24, safeTop - (Config.shared.islandTopGap + Config.shared.islandBottomGap) * k)
    }
    /// macOS's compact pill is 132.5 pt across a 59 pt cutout: 36.75 pt a side.
    @MainActor var systemWing: CGFloat { pillHeight * 36.75 / 33 }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    @MainActor var shape: ScreenShape {
        guard safeAreaInsets.top > 0,
              let l = auxiliaryTopLeftArea?.width,
              let r = auxiliaryTopRightArea?.width else {
            return ScreenShape(kind: .none, cutoutWidth: 0, safeTop: max(menubarHeight, 24))
        }
        let w = frame.width - l - r
        let forced = Config.shared.cutout     // "auto" | "notch" | "island"
        let kind: CutoutKind = forced == "notch" ? .notch
            : forced == "island" ? .island
            : (w < ScreenShape.islandMaxWidth ? .island : .notch)
        return ScreenShape(kind: kind, cutoutWidth: w, safeTop: safeAreaInsets.top)
    }
}

/// A rounded rectangle whose corners are circular arcs, one cubic each, with
/// the same elements in the same order whatever the size — so a spring can
/// morph the pill (radius = h/2) into the expanded card and back.
func roundedPath(_ r: CGRect, radius: CGFloat) -> CGPath {
    let rad = max(0, min(radius, r.width / 2, r.height / 2))
    let k: CGFloat = 0.5522847498 * rad
    let p = CGMutablePath()
    let (x0, x1, y0, y1) = (r.minX, r.maxX, r.minY, r.maxY)
    p.move(to: CGPoint(x: x0 + rad, y: y1))
    p.addLine(to: CGPoint(x: x1 - rad, y: y1))
    p.addCurve(to: CGPoint(x: x1, y: y1 - rad),
               control1: CGPoint(x: x1 - rad + k, y: y1), control2: CGPoint(x: x1, y: y1 - rad + k))
    p.addLine(to: CGPoint(x: x1, y: y0 + rad))
    p.addCurve(to: CGPoint(x: x1 - rad, y: y0),
               control1: CGPoint(x: x1, y: y0 + rad - k), control2: CGPoint(x: x1 - rad + k, y: y0))
    p.addLine(to: CGPoint(x: x0 + rad, y: y0))
    p.addCurve(to: CGPoint(x: x0, y: y0 + rad),
               control1: CGPoint(x: x0 + rad - k, y: y0), control2: CGPoint(x: x0, y: y0 + rad - k))
    p.addLine(to: CGPoint(x: x0, y: y1 - rad))
    p.addCurve(to: CGPoint(x: x0 + rad, y: y1),
               control1: CGPoint(x: x0, y: y1 - rad + k), control2: CGPoint(x: x0 + rad - k, y: y1))
    p.closeSubpath()
    return p
}

/// Is macOS showing its own Live Activity in the island right now, and how
/// wide is it? There is no API for this, so look: grab one row of pixels
/// through the pill (our own windows excluded) and find the black run around
/// the camera, bounded by the system pill's grey hairline.
///
/// Needs Screen Recording permission. Without it every screen reads "free"
/// and Notchling simply takes the centre (and gets covered while a video plays).
@MainActor
final class SystemIslandProbe {
    static let shared = SystemIslandProbe()

    /// Global x-range (screen points) of the system pill, per display; absent = free.
    private(set) var spans: [CGDirectDisplayID: ClosedRange<CGFloat>] = [:]
    var onChange: (() -> Void)?

    private var timer: Timer?
    private var busy = false
    private var asked = false
    private var content: SCShareableContent?
    private var contentAt = Date.distantPast
    /// Polled only while there is something to place; idle costs nothing.
    var wanted = false { didSet { if wanted != oldValue { reschedule() } } }

    var enabled: Bool {
        Config.shared.detectSystemIsland && ProcessInfo.processInfo.environment["NOTCHLING_NO_PROBE"] == nil
    }

    func span(for screen: NSScreen) -> ClosedRange<CGFloat>? {
        // Debug: NOTCHLING_FAKE_SYSTEM_ISLAND=<width> pretends macOS shows a pill that wide.
        if let w = ProcessInfo.processInfo.environment["NOTCHLING_FAKE_SYSTEM_ISLAND"].flatMap(Double.init),
           screen.shape.kind == .island {
            let mid = screen.frame.midX
            return (mid - w / 2) ... (mid + w / 2)
        }
        return spans[screen.displayID]
    }

    func reschedule() {
        timer?.invalidate()
        timer = nil
        guard enabled, wanted else {
            if !spans.isEmpty { spans = [:]; onChange?() }
            return
        }
        guard NSScreen.screens.contains(where: { $0.shape.kind == .island }) else { return }
        if !CGPreflightScreenCaptureAccess() {
            if !asked { asked = true; CGRequestScreenCaptureAccess() }
            debugLog("probe: no Screen Recording permission")
        }
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    func screensChanged() {
        content = nil
        reschedule()
    }

    private func poll() {
        let allowed = CGPreflightScreenCaptureAccess()
        debugLog("probe: poll busy=\(busy) allowed=\(allowed) wanted=\(wanted)")
        guard !busy, allowed else { return }
        let screens = NSScreen.screens.filter { $0.shape.kind == .island }
        guard !screens.isEmpty else { return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            if content == nil || Date().timeIntervalSince(contentAt) > 30 {
                content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                contentAt = Date()
            }
            guard let content else { debugLog("probe: no shareable content"); return }
            let me = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
            var next: [CGDirectDisplayID: ClosedRange<CGFloat>] = [:]
            for screen in screens {
                guard let display = content.displays.first(where: { $0.displayID == screen.displayID }) else { continue }
                if let s = await measure(screen, display: display, excluding: me) { next[screen.displayID] = s }
            }
            if next != spans {
                debugLog("probe: system island \(next)")
                spans = next
                onChange?()
            }
        }
    }

    /// Half-width of the strip we look at, either side of the camera.
    private let reach: CGFloat = 240

    private func measure(_ screen: NSScreen, display: SCDisplay,
                         excluding me: [SCRunningApplication]) async -> ClosedRange<CGFloat>? {
        let shape = screen.shape
        let h = shape.pillHeight
        let top = shape.pillTop
        // A row 6 pt into the pill: above the album art / waveform the system
        // draws in the middle, still on solid black.
        let inset: CGFloat = 6
        let cx = screen.frame.width / 2
        let filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
        // macOS draws its island pill in the menu bar's layer; without this the
        // strip comes back transparent where the pill is (seen after a reboot).
        if #available(macOS 14.2, *) { filter.includeMenuBar = true }
        let cfg = SCStreamConfiguration()
        cfg.sourceRect = CGRect(x: cx - reach, y: top + inset, width: reach * 2, height: 1)
        cfg.width = Int(reach * 2)
        cfg.height = 1
        cfg.showsCursor = false
        // Debug: NOTCHLING_PROBE_DUMP=<dir> saves the whole top strip once, as the probe sees it.
        if let dir = ProcessInfo.processInfo.environment["NOTCHLING_PROBE_DUMP"] {
            let full = SCStreamConfiguration()
            full.sourceRect = CGRect(x: cx - reach, y: 0, width: reach * 2, height: 50)
            full.width = Int(reach * 4); full.height = 100
            full.showsCursor = false
            if let im = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: full),
               let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: dir + "/probe.png") as CFURL,
                                                          "public.png" as CFString, 1, nil) {
                CGImageDestinationAddImage(dest, im, nil)
                CGImageDestinationFinalize(dest)
            }
        }
        // The whole pill-high strip at 2 px per point. At 1 px per point the
        // Retina downscale shifted the pill ~5 pt left (measured against a 2×
        // grab), enough to park the circle on top of it.
        // Whole points only: ScreenCaptureKit rounds a fractional rect outward
        // (6.5…39.5 became 6…40) and then squeezed the wider-aspect result
        // into our image, shifting the pill ~5 pt left.
        let y0 = top.rounded(.down)
        let stripH = (top + h).rounded(.up) - y0
        cfg.sourceRect = CGRect(x: cx - reach, y: y0, width: reach * 2, height: stripH)
        cfg.width = Int(reach * 4)
        cfg.height = Int(stripH * 2)
        cfg.preservesAspectRatio = false
        let img: CGImage
        do { img = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg) }
        catch { debugLog("probe: capture failed \(error)"); return nil }
        if let dir = ProcessInfo.processInfo.environment["NOTCHLING_PROBE_DUMP"],
           let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: dir + "/strip.png") as CFURL,
                                                      "public.png" as CFString, 1, nil) {
            CGImageDestinationAddImage(dest, img, nil)
            CGImageDestinationFinalize(dest)
        }

        let w = img.width, hh = img.height
        var px = [UInt8](repeating: 0, count: w * hh * 4)
        guard let ctx = CGContext(data: &px, width: w, height: hh, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: hh))
        // Row 0 of `px` is the top of the strip.
        func lum(_ x: Int, _ y: Int) -> Int {
            let i = (y * w + x) * 4
            return Int(max(px[i], px[i + 1], px[i + 2]))
        }
        func dark(_ x: Int, _ y: Int) -> Bool { lum(x, y) < 24 }
        let edgeX = Int(8 * CGFloat(w) / (reach * 2))
        let scale = CGFloat(w) / (reach * 2)
        let mid = w / 2
        let edgeRow = min(hh - 1, Int((top - y0 + inset) * scale))  // 6 pt into the pill: above its content
        let midRow = hh / 2

        // Black backdrop (full-screen top band, dark wallpaper): the pill
        // can't be told from it, so look for what macOS puts *inside* it —
        // album art, waveform, activity icons — beside the camera.
        let backdropDark = dark(edgeX, midRow) && dark(w - 1 - edgeX, midRow) && dark(edgeX, edgeRow) && dark(w - 1 - edgeX, edgeRow)
        if backdropDark {
            // Only right beside the camera: macOS's compact content sits
            // within its 36.75 pt wings, and always has a leading element
            // (album art, app icon). Menu-bar icons further out once passed
            // for a pill and pushed a lone Grok session into the circle.
            let camHalf = Int((shape.cutoutWidth / 2 + 2) * scale)
            let span = Int((shape.cutoutWidth / 2 + 45) * scale)
            var lo = Int.max, hi = Int.min
            for y in stride(from: Int(CGFloat(hh) * 0.25), to: Int(CGFloat(hh) * 0.8), by: 1) {
                for x in max(0, mid - span)..<min(w, mid + span) where abs(x - mid) > camHalf {
                    if lum(x, y) > 60 { lo = min(lo, x); hi = max(hi, x) }
                }
            }
            debugLog("probe: dark backdrop, content \(lo == .max ? "none" : "\(lo)…\(hi)")")
            if lo != .max, lo > mid - camHalf { debugLog("probe: nothing left of the camera — not a pill"); return nil }
            guard lo != .max else { return nil }
            // Content sits 11.5 pt in from each round end (measured).
            let end = 11.5 * h / 33
            let left = min(CGFloat(lo) / scale - end, (reach - shape.cutoutWidth / 2) - end * 3)
            let right = max(CGFloat(hi + 1) / scale + end, (reach + shape.cutoutWidth / 2) + end * 3)
            let minX = screen.frame.minX + cx - reach + left
            return minX ... (screen.frame.minX + cx - reach + right)
        }

        // Lit backdrop: the pill is the black run around the camera, bounded
        // by the menu bar either side.
        guard dark(mid, edgeRow) else { return nil }
        var l = mid, r = mid
        while l > 0, dark(l - 1, edgeRow) { l -= 1 }
        while r < w - 1, dark(r + 1, edgeRow) { r += 1 }
        debugLog("probe: lit backdrop, dark run \(l)…\(r)")
        if l == 0 || r == w - 1 { return nil }
        var runW = CGFloat(r - l + 1) / scale
        // The row cuts the round ends short of their widest point.
        let rad = h / 2, dy = rad - inset
        let shrink = rad - (rad * rad - dy * dy).squareRoot()
        runW += shrink * 2
        // Just the bare cutout, or our own leftovers: nothing of the system's.
        guard runW > shape.cutoutWidth + 12 else { return nil }
        let minX = screen.frame.minX + cx - reach + CGFloat(l) / scale - shrink
        return minX ... (minX + runW)
    }
}
