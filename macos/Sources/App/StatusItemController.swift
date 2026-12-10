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
        // Length follows the digit image, in points. A fixed slot smaller than the
        // image is what clipped the icon and made macOS show an overflow chevron.
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        if let button = item.button {
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleProportionallyDown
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
        let image = MenuBarDigits.image(clock)
        item.button?.image = image
        let width = image.size.width
        if abs(item.length - width) > 0.5 {
            item.length = width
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
