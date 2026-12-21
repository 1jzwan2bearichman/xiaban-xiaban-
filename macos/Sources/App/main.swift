import AppKit

/// Built against the macOS 13 AppKit surface (`-target *-apple-macosx13.0`).
/// The widget is an accessory (menu bar) app: it does not take a Dock tile while
/// running, so a login item cannot steal the login session. Finder and a Dock
/// shortcut still use AppIcon.icns.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var session: Session!
    private var panel: NSPanel!
    private var status: StatusItemController!
    private var settings: SettingsController!
    private var frameTimer: Timer?
    private var screenAsleep = false
    private var lastLogic = Date.distantPast
    private var observers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Single instance: two copies would write the same state.json and
        // overwrite each other's settings and clock record. Hand off to the
        // copy that is already running (the lower pid wins a simultaneous
        // launch, so both do not quit) and exit before touching any state.
        if let bundleID = Bundle.main.bundleIdentifier {
            let mine = ProcessInfo.processInfo.processIdentifier
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != mine && $0.processIdentifier < mine }
            if let existing = others.first {
                existing.activate(options: [.activateAllWindows])
                NSApp.terminate(nil)
                return
            }
        }
        // Accessory: no Dock tile, no focus steal. Login launch stays in the background.
        NSApp.setActivationPolicy(.accessory)
        let store = AppStore()
        let catalog = loadCatalog()
        session = Session(store: store, catalog: catalog)
        panel = WidgetWindow.make(session: session)
        settings = SettingsController(session: session)
        status = StatusItemController(session: session) { [weak self] in
            self?.settings.show()
        }
        observeScreenSleep()
        observeScreenChanges()
        startFrameTimer()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panel?.orderFrontRegardless()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        frameTimer?.invalidate()
        frameTimer = nil
        let center = NSWorkspace.shared.notificationCenter
        for observer in observers {
            center.removeObserver(observer)
        }
        observers.removeAll()
        session?.flush()
    }

    /// Logic is cheap and runs a few times a second. Drawing is skipped when the
    /// widget is covered or the display is asleep, and the timer is not in
    /// `.common` mode so it does not run while a menu is tracking.
    private func frame() {
        let now = Date()
        if now.timeIntervalSince(lastLogic) >= 0.25 {
            lastLogic = now
            session.tick(now: now)
            status.refresh()
        }
        let visible = panel.occlusionState.contains(.visible)
        let timerInterval = frameTimer?.timeInterval ?? 0
        if !visible {
            // Covered by other windows: wake about twice a second, don't redraw, don't take clicks.
            if let view = panel.contentView as? WidgetView, !view.isInteracting, !panel.ignoresMouseEvents {
                panel.ignoresMouseEvents = true
            }
            // 0.2s, not 0.5s: the 0.25s logic gate still passes about four
            // times a second, so menu-bar seconds keep ticking while the
            // widget itself is covered. Still no redraw.
            if timerInterval != 0.2 { startFrameTimer(interval: 0.2) }
            return
        }
        updateClickThrough()
        if timerInterval >= 0.2 {
            startFrameTimer()
            return
        }
        panel.contentView?.needsDisplay = true
    }

    private func startFrameTimer(interval override: TimeInterval? = nil) {
        frameTimer?.invalidate()
        guard !screenAsleep else {
            frameTimer = nil
            return
        }
        // 30 fps only while the widget is on screen. Tolerance stays small so blinks
        // and the jelly pop don't stutter. The covered-window timer uses a looser tolerance.
        let interval = override ?? (1.0 / 30.0)
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            self?.frame()
        }
        timer.tolerance = override == nil ? 0.004 : 0.1
        RunLoop.main.add(timer, forMode: .default)
        frameTimer = timer
    }

    private func observeScreenSleep() {
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(
            forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.screenAsleep = true
            self?.frameTimer?.invalidate()
            self?.frameTimer = nil
        })
        observers.append(center.addObserver(
            forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.screenAsleep = false
            self.startFrameTimer()
        })
    }

    /// Display unplugged / resolution changed: pull the widget back onscreen
    /// instead of leaving it stranded until the next launch.
    private func observeScreenChanges() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self, let panel = self.panel else { return }
            let clamped = WidgetWindow.clampedOrigin(panel.frame.origin, size: panel.frame.size)
            if clamped != panel.frame.origin {
                panel.setFrameOrigin(clamped)
                self.session?.setOrigin(x: clamped.x, y: clamped.y)
            }
        }
    }

    /// The panel only accepts clicks while the pointer is over the card, so the
    /// desktop and other windows stay clickable. A drag keeps events until mouseUp,
    /// even after the pointer leaves the card. Polling `NSEvent.mouseLocation`
    /// does not need Accessibility. Called on the existing visible-widget frame,
    /// not on its own timer.
    private func updateClickThrough() {
        guard let view = panel.contentView as? WidgetView else { return }
        if view.isInteracting {
            if NSEvent.pressedMouseButtons == 0 {
                // mouseUp was missed somehow; don't intercept clicks forever.
                view.cancelInteraction()
            } else {
                if panel.ignoresMouseEvents { panel.ignoresMouseEvents = false }
                return
            }
        }
        // Only the visible card counts; the transparent right strip of the
        // 420pt window must let clicks through to the desktop.
        let interactive = NSRect(
            x: panel.frame.minX, y: panel.frame.minY,
            width: WidgetMetrics.interactiveWidth, height: panel.frame.height
        )
        let inside = interactive.contains(NSEvent.mouseLocation)
        if panel.ignoresMouseEvents == inside {
            panel.ignoresMouseEvents = !inside
        }
    }

    private func loadCatalog() -> CopyCatalog {
        if let url = Bundle.main.url(forResource: "copy", withExtension: "json"),
           let catalog = CopyCatalog.load(from: url) {
            return catalog
        }
        let dev = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("copy/copy.json")
        if let catalog = CopyCatalog.load(from: dev) { return catalog }
        return .fallback
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
