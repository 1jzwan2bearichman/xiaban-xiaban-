import Foundation

struct PersistedState: Codable {
    var offHour: Int
    var offMinute: Int
    var workSeconds: Int
    var day: String?
    var clockIn: Int?
    var clockOut: Int?
    var makeup: Bool
    var announcedDay: String?
    var announcedStage: String?
    var originX: Double?
    var originY: Double?

    static let empty = PersistedState(
        offHour: 18, offMinute: 30, workSeconds: 8 * 3600,
        day: nil, clockIn: nil, clockOut: nil, makeup: false,
        announcedDay: nil, announcedStage: nil, originX: nil, originY: nil
    )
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
            state = .empty
        }
    }

    static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Xiaban", isDirectory: true).appendingPathComponent("state.json")
    }

    var schedule: Schedule {
        let candidate = Schedule(offHour: state.offHour, offMinute: state.offMinute, workSeconds: state.workSeconds)
        return candidate.isValid ? candidate : .default
    }

    func record(today: DayKey) -> DayRecord {
        guard let storage = state.day, let day = DayKey(storage: storage) else {
            return .empty(on: today)
        }
        return DayRecord(day: day, clockIn: state.clockIn, clockOut: state.clockOut, makeup: state.makeup)
            .rolled(to: today)
    }

    func save(schedule: Schedule, record: DayRecord, announcedDay: String?, announcedStage: Stage?, origin: (x: Double, y: Double)?) {
        state.offHour = schedule.offHour
        state.offMinute = schedule.offMinute
        state.workSeconds = schedule.workSeconds
        state.day = record.day.storage
        state.clockIn = record.clockIn
        state.clockOut = record.clockOut
        state.makeup = record.makeup
        state.announcedDay = announcedDay
        state.announcedStage = announcedStage?.rawValue
        if let origin {
            state.originX = origin.x
            state.originY = origin.y
        }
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
