import AppKit

/// `NOTCHLING_DEBUG=1 /Applications/Notchling.app/Contents/MacOS/Notchling` prints these.
let debugEnabled = ProcessInfo.processInfo.environment["NOTCHLING_DEBUG"] == "1"
func debugLog(_ msg: @autoclosure () -> String) {
    guard debugEnabled else { return }
    FileHandle.standardError.write(Data((msg() + "\n").utf8))
}

extension NSScreen {
    var hasNotch: Bool { safeAreaInsets.top > 0 }
    var menubarHeight: CGFloat { frame.maxY - visibleFrame.maxY }

    /// Real notch size, padded per Config. A screen without a notch gets a
    /// near-zero one: its capsule is then just icon + clock side by side, a
    /// small pill in the middle of the menu bar.
    @MainActor var notchSize: CGSize {
        if hasNotch,
           let l = auxiliaryTopLeftArea?.width,
           let r = auxiliaryTopRightArea?.width {
            return CGSize(width: frame.width - l - r + Config.shared.widthPadding,
                          height: safeAreaInsets.top + Config.shared.heightPadding)
        }
        return CGSize(width: 4, height: max(menubarHeight, 24))
    }
}

final class NotchPanel: NSPanel {
    override init(contentRect: NSRect, styleMask: NSWindow.StyleMask,
                  backing: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: styleMask, backing: backing, defer: flag)
        isFloatingPanel = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isReleasedWhenClosed = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        level = .mainMenu + 3
        appearance = NSAppearance(named: .darkAqua)
        collectionBehavior = [.fullScreenAuxiliary, .stationary, .canJoinAllSpaces, .ignoresCycle]
        ignoresMouseEvents = true    // display only, until the mouse is on the capsule
        acceptsMouseMovedEvents = true
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// One capsule on one screen. Every screen shows the same state; each has its
/// own hover.
@MainActor
final class Island {
    let panel: NotchPanel
    let view: IslandView
    var openWork: DispatchWorkItem?
    var collapseWork: DispatchWorkItem?
    init(panel: NotchPanel, view: IslandView) { self.panel = panel; self.view = view }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var islands: [Island] = []
    private var views: [IslandView] { islands.map(\.view) }
    private var monitor: Monitor?
    private var configSource: DispatchSourceFileSystemObject?
    private var configTimer: Timer?
    private var mouseMonitors: [Any] = []
    private let model = CardModel()

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.setActivationPolicy(.accessory)   // no Dock icon, no Cmd-Tab

        Config.load()
        watchConfig()
        Chime.shared.prewarm()

        let m = Monitor()
        m.onChange = { [weak self] d in
            SystemIslandProbe.shared.wanted = d.phase != .idle
            self?.views.forEach { $0.render(d) }
            self?.recheckMouse()
        }
        m.onTick = { [weak self] in self?.views.forEach { $0.tick() } }
        m.onSessions = { [weak self, weak m] in
            guard let self, let m else { return }
            self.model.rows = m.rows
            SystemIslandProbe.shared.wanted = m.display.phase != .idle
            self.model.setAsks(m.asks)
            self.views.forEach { $0.cardChanged() }
            self.recheckMouse()
        }
        monitor = m
        m.onSessions?()     // the first scan ran inside Monitor.init, before this callback existed
        // Same for the probe: launched with a session already running (after a
        // reboot, say) and nothing changing, onChange never fires — it must
        // start from the state as it is now, not wait for the next change.
        SystemIslandProbe.shared.wanted = m.display.phase != .idle

        model.onOpenSession = { row in
            if row.pid > 0 { _ = ProcessTree.activateOwner(of: row.pid) }
        }
        model.onHeight = { [weak self] in self?.views.forEach { $0.cardChanged() } }
        model.onAnswered = { [weak self] in
            self?.views.forEach { $0.cardChanged() }
            self?.recheckMouse()
        }
        UsageStore.shared.onChange = { [weak self] in
            guard let self else { return }
            self.model.claude = UsageStore.shared.claude
            self.model.codex = UsageStore.shared.codex
            self.model.grok = UsageStore.shared.grok
            self.views.forEach { $0.cardChanged() }
        }
        UsageStore.shared.start()

        SystemIslandProbe.shared.onChange = { [weak self] in self?.placeAroundSystemIsland() }
        build()

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.build()
                SystemIslandProbe.shared.screensChanged()
            }
        }

        // Debug: NOTCHLING_HOVER_PATH="x,y;x,y;…" (screen points, origin bottom-left)
        // walks the hover code along those points, ~0.04 s apart, ignoring the
        // real mouse — the same path as real hovering, without touching it.
        if let spec = ProcessInfo.processInfo.environment["NOTCHLING_HOVER_PATH"] {
            let pts = spec.split(separator: ";").compactMap { p -> NSPoint? in
                let c = p.split(separator: ",").compactMap { Double($0) }
                return c.count == 2 ? NSPoint(x: c[0], y: c[1]) : nil
            }
            fakeMouse = true
            for (i, pt) in pts.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5 + Double(i) * 0.04) { [weak self] in
                    MainActor.assumeIsolated { self?.fakePoint = pt; self?.hover(at: pt) }
                }
            }
            return
        }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            MainActor.assumeIsolated { self?.hover(at: NSEvent.mouseLocation) }
        } { mouseMonitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] e in
            MainActor.assumeIsolated { self?.hover(at: NSEvent.mouseLocation) }
            return e
        } { mouseMonitors.append(l) }
    }

    // MARK: - Hover / click

    /// The capsule moved or changed size under a still mouse.
    private func recheckMouse() { hover(at: fakeMouse ? fakePoint : NSEvent.mouseLocation) }
    private var fakeMouse = false
    private var fakePoint = NSPoint(x: -1, y: -1)

    private func hover(at p: NSPoint) {
        for island in islands { hover(island, at: p) }
    }

    private func hover(_ island: Island, at p: NSPoint) {
        let panel = island.panel, view = island.view
        let onScreen = panel.convertToScreen(view.convert(view.capsuleRect, to: nil))
        let inside = onScreen.insetBy(dx: -6, dy: -6).contains(p)
        if inside {
            view.hoverMoved(to: view.convert(panel.convertPoint(fromScreen: p), from: nil))
        }
        // Take the mouse only where we actually draw — the panel is far bigger
        // than the capsule, and an approval card that opened on its own must not
        // swallow clicks meant for the window under it.
        panel.ignoresMouseEvents = !inside

        guard Config.shared.hoverExpand else { return }
        if inside {
            island.collapseWork?.cancel()
            island.collapseWork = nil
            guard !view.expanded, island.openWork == nil else { return }
            // Over the bare notch, wait a beat: the mouse often just passes by
            // on its way along the menu bar.
            let dwell = view.current.phase == .idle && !view.showCard ? 0.25 : 0
            let work = DispatchWorkItem { [weak self, weak island] in
                MainActor.assumeIsolated {
                    guard let island else { return }
                    island.openWork = nil
                    self?.setExpanded(island, true)
                }
            }
            island.openWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + dwell, execute: work)
        } else {
            island.openWork?.cancel()
            island.openWork = nil
            if view.expanded, island.collapseWork == nil {
                let work = DispatchWorkItem { [weak self, weak island] in
                    MainActor.assumeIsolated {
                        guard let island else { return }
                        self?.setExpanded(island, false)
                    }
                }
                island.collapseWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
            }
        }
    }

    private func setExpanded(_ island: Island, _ on: Bool) {
        // Debug hover (NOTCHLING_FORCE_HOVER) stays open whatever the mouse does.
        if !on, ProcessInfo.processInfo.environment["NOTCHLING_FORCE_HOVER"] != nil { return }
        island.collapseWork?.cancel()
        island.collapseWork = nil
        let view = island.view
        guard view.expanded != on else { return }
        if on {
            UsageStore.shared.refresh()
            model.now = Date()
        }
        view.expanded = on
        recheckMouse()
    }

    // MARK: - Config hot reload

    /// Editors usually save by writing a temp file and renaming it over the
    /// original, which orphans the watched fd — so re-arm after every event
    /// and poll until the file exists.
    private func watchConfig() {
        let path = Config.url.path
        let fd = open(path, O_EVTONLY)
        if fd >= 0 {
            let s = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd, eventMask: [.write, .extend, .rename, .delete], queue: .main)
            s.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    Config.load()
                    self?.build()
                    SystemIslandProbe.shared.reschedule()
                    self?.configSource?.cancel()
                    self?.configSource = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                        MainActor.assumeIsolated { self?.watchConfig() }
                    }
                }
            }
            s.setCancelHandler { close(fd) }
            s.resume()
            configSource = s
        } else if configTimer == nil {
            configTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, FileManager.default.fileExists(atPath: path) else { return }
                    self.configTimer?.invalidate()
                    self.configTimer = nil
                    Config.load()
                    self.build()
                    self.watchConfig()
                }
            }
        }
    }

    // MARK: - Window

    /// Which screens get a capsule — Config.screens:
    ///   "all"   every screen; notch-less ones get a small pill (default)
    ///   "notch" only the notched screen (falls back to the main one with fakeNotch)
    ///   "main"  only the screen that has the menu bar focus (NSScreen.main)
    private func targetScreens() -> [NSScreen] {
        let all = NSScreen.screens
        switch Config.shared.screens {
        case "notch":
            if let n = all.first(where: { $0.hasNotch }) { return [n] }
            return Config.shared.fakeNotch ? NSScreen.main.map { [$0] } ?? [] : []
        case "main":
            return NSScreen.main.map { [$0] } ?? []
        default:
            return all
        }
    }

    private func build() {
        islands.forEach { $0.panel.close() }
        islands = []
        for screen in targetScreens() { islands.append(makeIsland(on: screen)) }
    }

    private func makeIsland(on screen: NSScreen) -> Island {
        // One fixed-size window; only the layers inside move. Resizing the
        // window per frame stutters.
        let size = CGSize(width: 760, height: 620)
        let p = NotchPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel, .utilityWindow, .hudWindow],
            backing: .buffered, defer: false)

        let v = IslandView(notchSize: screen.notchSize, shape: screen.shape, model: model)
        v.frame = NSRect(origin: .zero, size: size)
        v.onClick = { [weak v] in
            guard let d = v?.current, d.pid > 0 else { return }
            _ = ProcessTree.activateOwner(of: d.pid)
        }
        v.onCardVisibility = { [weak self] in self?.syncCardVisible() }
        v.onBubbleClick = { [weak v] primary in
            guard let d = v?.current else { return }
            let pid = primary ? d.pid : d.secondPid
            if pid > 0 { _ = ProcessTree.activateOwner(of: pid) }
        }
        p.contentView = v
        // Debug: NOTCHLING_PREVIEW_DX=<pt> draws everything shifted sideways, to
        // look at the pill while macOS's own island sits on the camera.
        let dx = CGFloat(Double(ProcessInfo.processInfo.environment["NOTCHLING_PREVIEW_DX"] ?? "") ?? 0)
        p.setFrameOrigin(NSPoint(x: screen.frame.midX - size.width / 2 + dx,
                                 y: screen.frame.maxY - size.height))
        p.orderFrontRegardless()

        if let d = monitor?.display { v.render(d) }
        let island = Island(panel: p, view: v)
        place(island, on: screen)
        return island
    }

    /// Any card on any screen showing? Shared model, so one answer for all —
    /// SwiftUI's looping animations (the label shimmer) run only then.
    private func syncCardVisible() {
        let shown = islands.contains { $0.view.showCard }
        guard shown != model.visible else { return }
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                let now = self.islands.contains { $0.view.showCard }
                if now != self.model.visible { self.model.visible = now }
            }
        }
    }

    /// Tell each island view where macOS's own pill is, in its own coordinates.
    private func placeAroundSystemIsland() {
        for island in islands {
            guard let screen = island.panel.screen else { continue }
            place(island, on: screen)
        }
        recheckMouse()
    }

    private func place(_ island: Island, on screen: NSScreen) {
        guard island.view.shape.kind == .island else { return }
        let x0 = island.panel.frame.minX
        island.view.systemSpan = SystemIslandProbe.shared.span(for: screen)
            .map { ($0.lowerBound - x0) ... ($0.upperBound - x0) }
    }
}
