import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var session: Session!
    private var panel: NSPanel!
    private var status: StatusItemController!
    private var settings: SettingsController!
    private var timer: Timer?
    private var activity: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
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
