import Foundation

struct PersistedState: Codable {
    var startHour: Int?
    var startMinute: Int?
    var offHour: Int
    var offMinute: Int
    var workSeconds: Int
    var monthlySalaryCents: Int
    var currency: String
    var statusBarStyle: String
    var day: String?
    var announcedDay: String?
    var announcedStage: String?
    var originX: Double?
    var originY: Double?
    /// "yyyy-MM-dd" of a user-marked rest day. Optional: older saves lack it,
    /// and it stops matching by itself once the date passes.
    var restDay: String?
    /// Capsule copy rotation on/off. Optional: older saves default on.
    var copyRotation: Bool?

    static let empty = PersistedState(
        startHour: 9, startMinute: 30, offHour: 18, offMinute: 30, workSeconds: 8 * 3600, monthlySalaryCents: 0,
        currency: Currency.cny.rawValue, statusBarStyle: StatusBarStyle.untilOff.rawValue,
        day: nil,
        announcedDay: nil, announcedStage: nil, originX: nil, originY: nil
    )

    private enum CodingKeys: String, CodingKey {
        case startHour, startMinute, offHour, offMinute, workSeconds, monthlySalaryCents, currency, statusBarStyle
        case day
        case announcedDay, announcedStage, originX, originY, restDay, copyRotation
    }

    init(startHour: Int?, startMinute: Int?, offHour: Int, offMinute: Int, workSeconds: Int, monthlySalaryCents: Int, currency: String, statusBarStyle: String,
         day: String?,
         announcedDay: String?, announcedStage: String?, originX: Double?, originY: Double?, restDay: String? = nil, copyRotation: Bool? = nil) {
        self.startHour = startHour
        self.startMinute = startMinute
        self.offHour = offHour
        self.offMinute = offMinute
        self.workSeconds = workSeconds
        self.monthlySalaryCents = monthlySalaryCents
        self.currency = currency
        self.statusBarStyle = statusBarStyle
        self.day = day
        self.announcedDay = announcedDay
        self.announcedStage = announcedStage
        self.originX = originX
        self.originY = originY
        self.restDay = restDay
        self.copyRotation = copyRotation
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        startHour = try c.decodeIfPresent(Int.self, forKey: .startHour)
        startMinute = try c.decodeIfPresent(Int.self, forKey: .startMinute)
        offHour = try c.decode(Int.self, forKey: .offHour)
        offMinute = try c.decode(Int.self, forKey: .offMinute)
        workSeconds = try c.decode(Int.self, forKey: .workSeconds)
        // Older saves have no salary. Missing means the user has not entered one.
        monthlySalaryCents = try c.decodeIfPresent(Int.self, forKey: .monthlySalaryCents) ?? 0
        currency = try c.decodeIfPresent(String.self, forKey: .currency) ?? Currency.cny.rawValue
        statusBarStyle = try c.decodeIfPresent(String.self, forKey: .statusBarStyle) ?? StatusBarStyle.untilOff.rawValue
        // Legacy clockIn/clockOut/makeup/overtimeConfirmed/day keys in old
        // saves are ignored: v3.3 is countdown-only, unknown keys decode
        // harmlessly and are dropped on the next save.
        day = try c.decodeIfPresent(String.self, forKey: .day)
        announcedDay = try c.decodeIfPresent(String.self, forKey: .announcedDay)
        announcedStage = try c.decodeIfPresent(String.self, forKey: .announcedStage)
        originX = try c.decodeIfPresent(Double.self, forKey: .originX)
        originY = try c.decodeIfPresent(Double.self, forKey: .originY)
        restDay = try c.decodeIfPresent(String.self, forKey: .restDay)
        copyRotation = try c.decodeIfPresent(Bool.self, forKey: .copyRotation)
    }
}

/// Local file in Application Support. No network, no special permission.
final class AppStore {
    let fileURL: URL
    private(set) var state: PersistedState
    private let writer = DispatchQueue(label: "xiaban.state", qos: .utility)
    private static let maxFileBytes = 64 * 1024

    init(fileURL: URL = AppStore.defaultURL) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL),
           data.count <= Self.maxFileBytes,
           let decoded = try? JSONDecoder().decode(PersistedState.self, from: data) {
            state = decoded
        } else {
            // Keep an unreadable save for inspection instead of silently
            // overwriting the user's settings on the first persist.
            if FileManager.default.fileExists(atPath: fileURL.path) {
                let backup = fileURL.appendingPathExtension("bak")
                try? FileManager.default.removeItem(at: backup)
                try? FileManager.default.copyItem(at: fileURL, to: backup)
            }
            state = .empty
        }
    }

    static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Xiaban", isDirectory: true).appendingPathComponent("state.json")
    }

    var schedule: Schedule {
        var candidate = Schedule(
            startHour: state.startHour,
            startMinute: state.startMinute,
            offHour: state.offHour,
            offMinute: state.offMinute,
            workSeconds: state.workSeconds,
            monthlySalaryCents: min(max(0, state.monthlySalaryCents), 1_000_000_000),
            currency: Currency(rawValue: state.currency) ?? .cny,
            statusBarStyle: StatusBarStyle(rawValue: state.statusBarStyle) ?? .untilOff,
            copyRotation: state.copyRotation ?? true
        )
        if !candidate.isValid {
            let salary = min(max(0, state.monthlySalaryCents), 1_000_000_000)
            let currency = Currency(rawValue: state.currency) ?? .cny
            let style = StatusBarStyle(rawValue: state.statusBarStyle) ?? .untilOff
            candidate = .default
            candidate.monthlySalaryCents = salary
            candidate.currency = currency
            candidate.statusBarStyle = style
            candidate.copyRotation = state.copyRotation ?? true
        }
        return candidate
    }

    func save(schedule: Schedule, announcedDay: String?, announcedStage: Stage?, origin: (x: Double, y: Double)?, restDay: DayKey?) {
        state.startHour = schedule.startHour
        state.startMinute = schedule.startMinute
        state.offHour = schedule.offHour
        state.offMinute = schedule.offMinute
        state.workSeconds = schedule.workSeconds
        state.monthlySalaryCents = max(0, schedule.monthlySalaryCents)
        state.currency = schedule.currency.rawValue
        state.statusBarStyle = schedule.statusBarStyle.rawValue
        state.day = nil
        state.announcedDay = announcedDay
        state.announcedStage = announcedStage?.rawValue
        if let origin {
            state.originX = origin.x
            state.originY = origin.y
        }
        state.restDay = restDay?.storage
        state.copyRotation = schedule.copyRotation
        write()
    }

    /// Wait for the last save. Used only when quitting.
    func flush() {
        writer.sync {}
    }

    private func write() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(state) else { return }
        let url = fileURL
        writer.async {
            let directory = url.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let temporary = url.appendingPathExtension("tmp")
            do {
                try data.write(to: temporary, options: .atomic)
                if FileManager.default.fileExists(atPath: url.path) {
                    _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary)
                } else {
                    try FileManager.default.moveItem(at: temporary, to: url)
                }
            } catch {
                try? data.write(to: url, options: .atomic)
            }
        }
    }
}
