import AppKit

final class StatusItemController: NSObject, NSMenuDelegate {
    private let item: NSStatusItem
    private let session: Session
    private let onSettings: () -> Void
    private let status = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private var shownStatus = ""
    private var shownClock = ""
    private var menuIsOpen = false
    private var clockWhileMenuOpen: String?

    init(session: Session, onSettings: @escaping () -> Void) {
        self.session = session
        self.onSettings = onSettings
        // Fixed integer width, set once. A changing or fractional length can make the
        // menu bar relayout on every assignment (macOS 14 and later are picky about this).
        item = NSStatusBar.system.statusItem(withLength: 60)
        super.init()
        if let button = item.button {
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleNone
        }
        let menu = NSMenu()
        menu.delegate = self
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())
        let settings = menu.addItem(
            withTitle: "打开设置…",
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settings.target = self
        menu.addItem(.separator())
        let quit = menu.addItem(
            withTitle: "退出下班倒计时",
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quit.target = self
        item.menu = menu
        refresh()
    }

    func refresh() {
        let line = session.statusLine
        if line != shownStatus {
            shownStatus = line
            status.title = line
        }
        let moment = Moment(date: Date())
        let clock = ClockFormat.menuBarCountdown(now: moment.secondOfDay, off: session.schedule.offSeconds)
        guard clock != shownClock else { return }
        if menuIsOpen {
            clockWhileMenuOpen = clock
            return
        }
        applyClock(clock)
    }

    func menuWillOpen(_ menu: NSMenu) {
        menuIsOpen = true
        session.tick(now: Date())
        shownStatus = ""
        refresh()
    }

    func menuDidClose(_ menu: NSMenu) {
        menuIsOpen = false
        if let clock = clockWhileMenuOpen {
            clockWhileMenuOpen = nil
            applyClock(clock)
        }
    }

    private func applyClock(_ clock: String) {
        shownClock = clock
        item.button?.image = MenuBarCountdown.image(clock)
        item.button?.setAccessibilityLabel("距下班 \(clock)")
    }

    @objc private func openSettings() { onSettings() }

    @objc private func quit() { NSApp.terminate(nil) }
}
