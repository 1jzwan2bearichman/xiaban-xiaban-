import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var session: Session!
    private var panel: NSPanel!
    private var status: StatusItemController!
    private var settings: SettingsController!
    private var timer: Timer?
    private var activity: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Regular app so Finder and the Dock use AppIcon.icns instead of the generic icon.
        NSApp.setActivationPolicy(.regular)
        applyAppIcon()
        installMainMenu()
        let store = AppStore()
        let catalog = loadCatalog()
        session = Session(store: store, catalog: catalog)
        panel = WidgetWindow.make(session: session)
        settings = SettingsController(session: session)
        status = StatusItemController(session: session) { [weak self] in
            self?.settings.show()
        }
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep],
            reason: "刷新下班倒计时"
        )
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panel?.orderFrontRegardless()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let activity {
            ProcessInfo.processInfo.endActivity(activity)
        }
    }

    private func tick() {
        session.tick(now: Date())
        panel.contentView?.needsDisplay = true
        status.refresh()
    }

    private func applyAppIcon() {
        guard let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
              let image = NSImage(contentsOf: url) else { return }
        NSApp.applicationIconImage = image
    }

    private func installMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        let settingsItem = appMenu.addItem(
            withTitle: "打开设置…",
            action: #selector(showSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        appMenu.addItem(.separator())
        let quit = appMenu.addItem(
            withTitle: "退出下班倒计时",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quit.target = NSApp
        appItem.submenu = appMenu
        main.addItem(appItem)
        NSApp.mainMenu = main
    }

    @objc private func showSettings() {
        settings?.show()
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
