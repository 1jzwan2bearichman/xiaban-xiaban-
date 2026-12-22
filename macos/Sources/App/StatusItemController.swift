import AppKit

final class StatusItemController: NSObject, NSMenuDelegate {
    private let item: NSStatusItem
    private let session: Session
    private let onSettings: () -> Void
    private let status = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let restItem = NSMenuItem(title: "今天休息", action: nil, keyEquivalent: "")
    private var shownStatus = ""
    private var shownClock = ""
    private var shownStyle: StatusBarStyle?
    private var menuIsOpen = false
    private var clockWhileMenuOpen: String?

    init(session: Session, onSettings: @escaping () -> Void) {
        self.session = session
        self.onSettings = onSettings
        // Variable width follows the title. A fixed width shorter than the
        // digits, or a bitmap taller than the bar, is what cropped them.
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        if let button = item.button {
            button.image = nil
            button.imagePosition = .noImage
            button.font = MenuBarDigits.font
        }
        let menu = NSMenu()
        menu.delegate = self
        // Items enable/disable by stage and rest state, not by target validity.
        menu.autoenablesItems = false
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())
        restItem.action = #selector(restTapped)
        restItem.target = self
        menu.addItem(restItem)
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
        let clock = session.statusBarText(at: Date())
        // Same digits under a different style (e.g. 00:00:00) still need the
        // accessibility label updated.
        guard clock != shownClock || session.schedule.statusBarStyle != shownStyle else { return }
        if menuIsOpen {
            clockWhileMenuOpen = clock
            return
        }
        applyClock(clock)
    }

    func menuWillOpen(_ menu: NSMenu) {
        menuIsOpen = true
        session.tick(now: Date())
        updateMenuItems(now: Date())
        shownStatus = ""
        refresh()
    }

    private func updateMenuItems(now: Date) {
        let moment = Moment(date: now)
        restItem.state = session.isRestDay(moment) ? .on : .off
        restItem.isEnabled = session.schedule.isWorkday(moment.weekday)
    }

    func menuDidClose(_ menu: NSMenu) {
        menuIsOpen = false
        if clockWhileMenuOpen != nil {
            clockWhileMenuOpen = nil
            // Fresh value, not the one captured while the menu was open.
            applyClock(session.statusBarText(at: Date()))
        }
    }

    private func applyClock(_ clock: String) {
        shownClock = clock
        shownStyle = session.schedule.statusBarStyle
        if item.length != NSStatusItem.variableLength {
            item.length = NSStatusItem.variableLength
        }
        if let button = item.button {
            button.image = nil
            button.imagePosition = .noImage
            button.font = MenuBarDigits.font
            button.title = clock
        }
        item.button?.setAccessibilityLabel(
            session.statusBarAccessibilityLabel(clock: clock, at: Date())
        )
    }

    @objc private func restTapped() {
        session.toggleRestToday(now: Date())
        refresh()
    }

    @objc private func openSettings() { onSettings() }

    @objc private func quit() { NSApp.terminate(nil) }
}
