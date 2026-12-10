import Foundation

/// Local civil time. Weekday is ISO: 1 = Monday … 7 = Sunday.
struct Moment: Equatable {
    var year: Int
    var month: Int
    var day: Int
    var weekday: Int
    var secondOfDay: Int

    var dayKey: DayKey { DayKey(year: year, month: month, day: day) }

    init(year: Int, month: Int, day: Int, weekday: Int, secondOfDay: Int) {
        self.year = year
        self.month = month
        self.day = day
        self.weekday = weekday
        self.secondOfDay = secondOfDay
    }

    init(date: Date, calendar: Calendar = .current) {
        let c = calendar
        let weekday = c.component(.weekday, from: date)
        let iso = weekday == 1 ? 7 : weekday - 1
        self.init(
            year: c.component(.year, from: date),
            month: c.component(.month, from: date),
            day: c.component(.day, from: date),
            weekday: iso,
            secondOfDay: c.component(.hour, from: date) * 3600
                + c.component(.minute, from: date) * 60
                + c.component(.second, from: date)
        )
    }
}

struct DayKey: Equatable, Codable, Hashable {
    var year: Int
    var month: Int
    var day: Int

    var storage: String { String(format: "%04d-%02d-%02d", year, month, day) }

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    init?(storage: String) {
        let parts = storage.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        self.init(year: y, month: m, day: d)
    }
}

/// Clock-out time and the daily work quota. Lunch and workdays stay fixed.
struct Schedule: Equatable, Codable {
    var offHour: Int
    var offMinute: Int
    var workSeconds: Int

    static let lunchStart = 12 * 3600
    static let lunchEnd = 13 * 3600
    static let workdays: Set<Int> = [1, 2, 3, 4, 5]
    static let minimumWork = 30 * 60
    static let maximumWork = 16 * 3600

    static let `default` = Schedule(offHour: 18, offMinute: 30, workSeconds: 8 * 3600)

    var offSeconds: Int { offHour * 3600 + offMinute * 60 }

    var offText: String { String(format: "%02d:%02d", offHour, offMinute) }

    func isWorkday(_ weekday: Int) -> Bool { Self.workdays.contains(weekday) }

    /// Start of day implied by clock-out and the quota, with lunch inside that span removed.
    /// Default 18:30 and 8 hours resolves to 09:30. Nil when the start would fall before midnight.
    var nominalStart: Int? {
        WorkMath.nominalStart(
            off: offSeconds,
            work: workSeconds,
            lunchStart: Self.lunchStart,
            lunchEnd: Self.lunchEnd
        )
    }

    var isValid: Bool {
        guard (0..<24).contains(offHour), (0..<60).contains(offMinute) else { return false }
        guard workSeconds >= Self.minimumWork, workSeconds <= Self.maximumWork else { return false }
        guard let start = nominalStart else { return false }
        return start >= 0 && start < offSeconds
    }
}

struct DayRecord: Equatable, Codable {
    var day: DayKey
    var clockIn: Int?
    var clockOut: Int?
    /// True when today's clock-in was a make-up backdated to the nominal start.
    var makeup: Bool

    static func empty(on day: DayKey) -> DayRecord {
        DayRecord(day: day, clockIn: nil, clockOut: nil, makeup: false)
    }

    /// A new calendar day drops yesterday, including a shift left open past midnight.
    func rolled(to today: DayKey) -> DayRecord {
        day == today ? self : .empty(on: today)
    }

    var isClockedIn: Bool { clockIn != nil && clockOut == nil }
    var isClockedOut: Bool { clockIn != nil && clockOut != nil }
}

enum Stage: String, Equatable {
    case weekendSleep
    case clockedOut
    case missedDayRest
    case notClockedIn
    case celebrate
    case overdue
    case quotaFull
    case lunch
    case lastHour
    case working

    /// Approved copy group. Lunch and the missed-day rest show nothing.
    var copyKey: String? {
        switch self {
        case .weekendSleep, .clockedOut: return "clocked_out_weekend"
        case .missedDayRest, .lunch: return nil
        case .notClockedIn: return "not_clocked_in"
        case .celebrate: return "offwork"
        case .overdue, .quotaFull: return "eight_hours_done"
        case .lastHour: return "last_stage"
        case .working: return "early"
        }
    }
}

enum Accent: String, Equatable {
    case notIn
    case working
    case lunch
    case lastHour
    case quota
    case celebrate
    case overdue
    case clockedOut
    case rest
    case weekend
}

enum PillKind: String, Equatable {
    case solid
    case dashed
    case check
}

struct Presentation: Equatable {
    var stage: Stage
    var accent: Accent
    var pillKind: PillKind
    var hoursLabel: String
    var hoursValue: String
    var hoursNumeric: Bool
    var offLabel: String
    var offValue: String
    var offNumeric: Bool
    var workedLine: String
    var pill: String
    /// Weekend replaces the two countdowns with this title.
    var weekendTitle: String?
}

enum ClockFormat {
    static func hms(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return String(format: "%02d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }

    static func hm(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return String(format: "%02d:%02d", s / 3600, (s % 3600) / 60)
    }

    /// Menu-bar countdown until today's clock-out. Floors to HH:MM.
    /// The last partial minute and any time after clock-out both read 00:00.
    static func menuBarCountdown(now secondOfDay: Int, off offSecond: Int) -> String {
        let remain = max(0, offSecond - secondOfDay)
        return hm(remain)
    }

    /// "8 小时", "7.5 小时", "7 小时 20 分", "30 分钟".
    static func amount(_ seconds: Int) -> String {
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        if m == 0 { return "\(h) 小时" }
        if m == 30 && h > 0 { return "\(h).5 小时" }
        if h == 0 { return "\(m) 分钟" }
        return "\(h) 小时 \(m) 分"
    }
}
