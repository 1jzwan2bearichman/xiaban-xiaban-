import AppKit

final class StatusItemController: NSObject, NSMenuDelegate {
    private let item: NSStatusItem
    private let session: Session
    private let onSettings: () -> Void
    private let status = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private var shownStatus = ""
    private var shownClock = ""

    init(session: Session, onSettings: @escaping () -> Void) {
        self.session = session
        self.onSettings = onSettings
        // Fixed width: tabular HH:MM never changes the item's size as the minutes tick.
        item = NSStatusBar.system.statusItem(withLength: MenuBarCountdown.canvasWidth)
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
        shownClock = clock
        item.button?.image = MenuBarCountdown.image(clock)
        item.button?.setAccessibilityLabel("距下班 \(clock)")
    }

    func menuWillOpen(_ menu: NSMenu) {
        session.tick(now: Date())
        shownStatus = ""
        refresh()
    }

    @objc private func openSettings() { onSettings() }

    @objc private func quit() { NSApp.terminate(nil) }
}
