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
    var clockIn: Int?
    var clockOut: Int?
    var makeup: Bool
    var announcedDay: String?
    var announcedStage: String?
    var originX: Double?
    var originY: Double?
    /// "yyyy-MM-dd" of a user-marked rest day. Optional: older saves lack it,
    /// and it stops matching by itself once the date passes.
    var restDay: String?
    /// Capsule copy rotation on/off. Optional: older saves default on.
    var copyRotation: Bool?
    /// Explicit overtime confirmation for today. Optional: older saves lack it.
    var overtimeConfirmed: Bool?

    static let empty = PersistedState(
        startHour: 9, startMinute: 30, offHour: 18, offMinute: 30, workSeconds: 8 * 3600, monthlySalaryCents: 0,
        currency: Currency.cny.rawValue, statusBarStyle: StatusBarStyle.untilOff.rawValue,
        day: nil, clockIn: nil, clockOut: nil, makeup: false,
        announcedDay: nil, announcedStage: nil, originX: nil, originY: nil
    )

    private enum CodingKeys: String, CodingKey {
        case startHour, startMinute, offHour, offMinute, workSeconds, monthlySalaryCents, currency, statusBarStyle
        case day, clockIn, clockOut, makeup
        case announcedDay, announcedStage, originX, originY, restDay, copyRotation, overtimeConfirmed
    }

    init(startHour: Int?, startMinute: Int?, offHour: Int, offMinute: Int, workSeconds: Int, monthlySalaryCents: Int, currency: String, statusBarStyle: String,
         day: String?, clockIn: Int?, clockOut: Int?, makeup: Bool,
         announcedDay: String?, announcedStage: String?, originX: Double?, originY: Double?, restDay: String? = nil, copyRotation: Bool? = nil, overtimeConfirmed: Bool? = nil) {
        self.startHour = startHour
        self.startMinute = startMinute
        self.offHour = offHour
        self.offMinute = offMinute
        self.workSeconds = workSeconds
        self.monthlySalaryCents = monthlySalaryCents
        self.currency = currency
        self.statusBarStyle = statusBarStyle
        self.day = day
        self.clockIn = clockIn
        self.clockOut = clockOut
        self.makeup = makeup
        self.announcedDay = announcedDay
        self.announcedStage = announcedStage
        self.originX = originX
        self.originY = originY
        self.restDay = restDay
        self.copyRotation = copyRotation
        self.overtimeConfirmed = overtimeConfirmed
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
        day = try c.decodeIfPresent(String.self, forKey: .day)
        clockIn = try c.decodeIfPresent(Int.self, forKey: .clockIn)
        clockOut = try c.decodeIfPresent(Int.self, forKey: .clockOut)
        makeup = try c.decodeIfPresent(Bool.self, forKey: .makeup) ?? false
        announcedDay = try c.decodeIfPresent(String.self, forKey: .announcedDay)
        announcedStage = try c.decodeIfPresent(String.self, forKey: .announcedStage)
        originX = try c.decodeIfPresent(Double.self, forKey: .originX)
        originY = try c.decodeIfPresent(Double.self, forKey: .originY)
        restDay = try c.decodeIfPresent(String.self, forKey: .restDay)
        copyRotation = try c.decodeIfPresent(Bool.self, forKey: .copyRotation)
        overtimeConfirmed = try c.decodeIfPresent(Bool.self, forKey: .overtimeConfirmed)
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

    func record(today: DayKey) -> DayRecord {
        guard let storage = state.day, let day = DayKey(storage: storage) else {
            return .empty(on: today)
        }
        // Drop out-of-range or reversed clock times from a damaged save
        // instead of showing e.g. a 277:46 clock-in pill.
        func sane(_ seconds: Int?) -> Int? {
            guard let seconds, (0..<24 * 3600).contains(seconds) else { return nil }
            return seconds
        }
        let clockIn = sane(state.clockIn)
        var clockOut = sane(state.clockOut)
        if let clockIn, let out = clockOut, out < clockIn { clockOut = nil }
        if clockIn == nil { clockOut = nil }
        return DayRecord(day: day, clockIn: clockIn, clockOut: clockOut, makeup: state.makeup && clockIn != nil, overtimeConfirmed: (state.overtimeConfirmed ?? false) && clockIn != nil)
            .rolled(to: today)
    }

    func save(schedule: Schedule, record: DayRecord, announcedDay: String?, announcedStage: Stage?, origin: (x: Double, y: Double)?, restDay: DayKey?) {
        state.startHour = schedule.startHour
        state.startMinute = schedule.startMinute
        state.offHour = schedule.offHour
        state.offMinute = schedule.offMinute
        state.workSeconds = schedule.workSeconds
        state.monthlySalaryCents = max(0, schedule.monthlySalaryCents)
        state.currency = schedule.currency.rawValue
        state.statusBarStyle = schedule.statusBarStyle.rawValue
        state.day = record.day.storage
        state.clockIn = record.clockIn
        state.clockOut = record.clockOut
        state.makeup = record.makeup
        state.overtimeConfirmed = record.overtimeConfirmed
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

    /// Wait for the last save. Used only when quitting, so a clock-out is not lost.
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
