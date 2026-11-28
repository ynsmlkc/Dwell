import AppKit

/// Dwell Notch: an anglerfish that lives around the MacBook notch and follows Claude Code
/// through the local Dwell daemon. It shows no ads and bills nothing: the status line does that.
final class App: NSObject, NSApplicationDelegate {
    private var panel: NSPanel!
    private let view = OceanView()
    private var screen: NSScreen?
    private var statusItem: NSStatusItem!
    private var timer: Timer?
    private var lastFrame = CACurrentMediaTime()

    private var demo: Mode?                  // nil = follow the daemon
    private var live = DaemonState()
    private var lastPhase = "idle"
    private var doneUntil: CFTimeInterval = 0
    private var nextPeek = CACurrentMediaTime() + 6
    private var peekUntil: CFTimeInterval = 0
    private var notchRect = NSRect.zero      // screen coordinates, for hover

    private var maxSize: CGSize { CGSize(width: view.notchW + 340, height: view.notchH + 86) }

    func applicationDidFinishLaunching(_ note: Notification) {
        if let ad = ProcessInfo.processInfo.environment["DWELL_NOTCH_AD"], !ad.isEmpty { view.adLine = ad }

        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .screenSaver
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = view
        place()
        panel.orderFrontRegardless()

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.place() }
        buildMenu()

        timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.frame() }
        RunLoop.main.add(timer!, forMode: .common)

        poll()
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.poll() }
    }

    /// Finds the notch and pins the panel to the top centre of that screen.
    private func place() {
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
        self.screen = screen
        placedFor = screen.frame
        if let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea, screen.safeAreaInsets.top > 0 {
            view.notchW = screen.frame.width - l.width - r.width
            view.notchH = screen.safeAreaInsets.top
        } else {
            // No notch (external display): pretend there is one under the menu bar.
            view.notchW = 190
            view.notchH = NSStatusBar.system.thickness
        }
        let s = maxSize
        let f = NSRect(x: screen.frame.midX - s.width / 2, y: screen.frame.maxY - s.height, width: s.width, height: s.height)
        panel.setFrame(f, display: true)
        view.frame = NSRect(origin: .zero, size: s)
        notchRect = NSRect(x: screen.frame.midX - view.notchW / 2, y: screen.frame.maxY - view.notchH,
                           width: view.notchW, height: view.notchH)
    }

    /// Screens come and go (an external display, Sidecar, a lid closing) and the notification
    /// is not always delivered in time, so the placement is also checked once a second.
    private var placedFor: NSRect = .zero
    private func placeIfScreensChanged() {
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
        if screen.frame != placedFor || self.screen != screen { place() }
    }

    private func poll() {
        placeIfScreensChanged()
        DispatchQueue.global(qos: .utility).async {
            let s = Daemon.read()
            DispatchQueue.main.async { self.apply(s) }
        }
    }

    private func apply(_ s: DaemonState) {
        let now = CACurrentMediaTime()
        if lastPhase == "showing" && s.phase != "showing" { doneUntil = now + 4 }
        lastPhase = s.phase
        live = s
        view.viewsToday = s.viewsToday
        if demo == nil {
            if let line = s.adLine {
                view.adLine = line
                view.adIsDemo = false
            } else if s.peekSupported {
                // Claude is working but no line is counting (no ad cached, or another session counts).
                view.adLine = ""
                view.adIsDemo = false
            }
        }
        view.statusText = !s.reachable ? "daemon not running" : s.paused ? "paused" : !s.authenticated ? "not signed in" : "on"
    }

    private func liveMode(now: CFTimeInterval) -> Mode {
        if live.reachable && !live.paused && live.phase == "showing" { return .working }
        if now < doneUntil { return .done }
        if now > nextPeek { peekUntil = now + 2.6; nextPeek = now + .random(in: 14...26) }
        return now < peekUntil ? .peek : .rest
    }

    private func frame() {
        let now = CACurrentMediaTime()
        let dt = min(0.05, now - lastFrame)
        lastFrame = now

        var m = demo ?? liveMode(now: now)
        if m == .rest || m == .peek {
            let mouse = NSEvent.mouseLocation
            if notchRect.insetBy(dx: -12, dy: -6).contains(mouse) { m = .hover }
        }
        view.mode = m
        view.step(dt: dt)
    }

    // MARK: - Menu bar

    private func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let img = NSImage(systemSymbolName: "fish", accessibilityDescription: "Dwell Notch") {
            img.isTemplate = true
            statusItem.button?.image = img
        } else {
            statusItem.button?.title = "dwell"
        }
        let menu = NSMenu()
        menu.addItem(item("Follow Claude (live)", #selector(setLive)))
        menu.addItem(.separator())
        for (title, m) in [("Demo: working", Mode.working), ("Demo: needs approval", .approval),
                           ("Demo: run finished", .done), ("Demo: lantern peek", .peek), ("Demo: closed", .rest)] {
            let i = item(title, #selector(setDemo(_:)))
            i.representedObject = m.rawValue
            menu.addItem(i)
        }
        menu.addItem(.separator())
        menu.addItem(item("Quit Dwell Notch", #selector(quit), key: "q"))
        statusItem.menu = menu
    }

    private func item(_ title: String, _ sel: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        i.target = self
        return i
    }

    @objc private func setLive() { demo = nil }
    @objc private func setDemo(_ sender: NSMenuItem) {
        demo = (sender.representedObject as? String).flatMap(Mode.init(rawValue:))
    }
    @objc private func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()

