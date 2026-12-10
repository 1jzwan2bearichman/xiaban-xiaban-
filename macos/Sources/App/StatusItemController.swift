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
        let clock = session.statusBarText(at: Date())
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
        if item.length != NSStatusItem.variableLength {
            item.length = NSStatusItem.variableLength
        }
        if let button = item.button {
            button.image = nil
            button.imagePosition = .noImage
            button.font = MenuBarDigits.font
            button.title = clock
        }
        let label: String
        switch session.schedule.statusBarStyle {
        case .untilOff: label = "距下班 \(clock)"
        case .worked: label = "已上班 \(clock)"
        case .earned: label = "今日已赚 \(clock)"
        }
        item.button?.setAccessibilityLabel(label)
    }

    @objc private func openSettings() { onSettings() }

    @objc private func quit() { NSApp.terminate(nil) }
}
