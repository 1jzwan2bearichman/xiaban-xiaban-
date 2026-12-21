import Foundation

/// Local civil time. Weekday is ISO: 1 = Monday … 7 = Sunday.
struct Moment: Equatable {
    var year: Int
    var month: Int
    var day: Int
    var weekday: Int
    var secondOfDay: Int
    /// secondOfDay plus sub-second part, for smoothly ticking earnings.
    var fractionalSecondOfDay: Double = 0

    var dayKey: DayKey { DayKey(year: year, month: month, day: day) }

    init(year: Int, month: Int, day: Int, weekday: Int, secondOfDay: Int) {
        self.year = year
        self.month = month
        self.day = day
        self.weekday = weekday
        self.secondOfDay = secondOfDay
        self.fractionalSecondOfDay = Double(secondOfDay)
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
        let startOfDay = c.startOfDay(for: date)
        self.fractionalSecondOfDay = date.timeIntervalSince(startOfDay)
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

/// Display currency. The amount the user types is already in this currency; nothing is converted.
enum Currency: String, Codable, Equatable, CaseIterable {
    case cny
    case usd
    case eur
    case gbp

    var code: String {
        switch self {
        case .cny: return "CNY"
        case .usd: return "USD"
        case .eur: return "EUR"
        case .gbp: return "GBP"
        }
    }

    /// Symbol used next to amounts. CNY and a generic yen sign share ¥, so menus also show the name and code.
    var symbol: String {
        switch self {
        case .cny: return "¥"
        case .usd: return "$"
        case .eur: return "€"
        case .gbp: return "£"
        }
    }

    /// Unit after the monthly-salary field.
    var unit: String {
        switch self {
        case .cny: return "元"
        case .usd: return "$"
        case .eur: return "€"
        case .gbp: return "£"
        }
    }

    var menuTitle: String {
        switch self {
        case .cny: return "人民币 CNY ¥"
        case .usd: return "美元 USD $"
        case .eur: return "欧元 EUR €"
        case .gbp: return "英镑 GBP £"
        }
    }
}

/// What the menu bar shows. Numbers only; the labels live in Settings.
enum StatusBarStyle: String, Codable, Equatable {
    case untilOff
    case worked
    case earned
}

/// Which of the three linked clocks the user just edited.
enum ScheduleEdit: Equatable {
    case start
    case off
    case work
}

/// Start, clock-out, and the daily quota. Lunch and workdays stay fixed.
/// The three clocks stay in agreement: counted time from start to clock-out, minus lunch, is the quota.
struct Schedule: Equatable, Codable {
    /// Nil on saves from before start was editable. Those still derive the start from clock-out and the quota.
    var startHour: Int? = nil
    var startMinute: Int? = nil
    var offHour: Int
    var offMinute: Int
    var workSeconds: Int
    /// Monthly pay in minor units (1/100 of the selected currency). 0 means unset.
    var monthlySalaryCents: Int = 0
    var currency: Currency = .cny
    var statusBarStyle: StatusBarStyle = .untilOff
    /// Capsule copy rotation: countdown flips to a copy line now and then.
    var copyRotation: Bool = true

    static let lunchStart = 12 * 3600
    static let lunchEnd = 13 * 3600
    static let workdays: Set<Int> = [1, 2, 3, 4, 5]
    static let minimumWork = 30 * 60
    static let maximumWork = 16 * 3600

    static let `default` = Schedule(startHour: 9, startMinute: 30, offHour: 18, offMinute: 30, workSeconds: 8 * 3600)

    var offSeconds: Int { offHour * 3600 + offMinute * 60 }

    var offText: String { String(format: "%02d:%02d", offHour, offMinute) }

    var explicitStart: Int? {
        guard let startHour, let startMinute else { return nil }
        guard (0..<24).contains(startHour), (0..<60).contains(startMinute) else { return nil }
        return startHour * 3600 + startMinute * 60
    }

    func isWorkday(_ weekday: Int) -> Bool { Self.workdays.contains(weekday) }

    /// The start the user set, or, for an older save, the start implied by clock-out and the quota.
    /// Default 18:30 and 8 hours is 09:30. Nil when that start does not fall on the same day.
    var nominalStart: Int? {
        if let start = explicitStart {
            return start < offSeconds ? start : nil
        }
        return WorkMath.nominalStart(
            off: offSeconds,
            work: workSeconds,
            lunchStart: Self.lunchStart,
            lunchEnd: Self.lunchEnd
        )
    }

    var isValid: Bool {
        guard (0..<24).contains(offHour), (0..<60).contains(offMinute) else { return false }
        guard workSeconds >= Self.minimumWork, workSeconds <= Self.maximumWork else { return false }
        guard let start = nominalStart, start >= 0, start < offSeconds else { return false }
        if explicitStart != nil {
            let counted = WorkMath.worked(
                from: start, to: offSeconds, lunchStart: Self.lunchStart, lunchEnd: Self.lunchEnd
            )
            guard counted == workSeconds else { return false }
        }
        return true
    }

    /// Keep start, clock-out, and the quota as one fact. Editing start or clock-out recomputes the quota
    /// (lunch removed). Editing the quota keeps the start and moves clock-out. Nil when the result
    /// leaves the day or the quota limits.
    func applying(start: Int, off: Int, work: Int, edited: ScheduleEdit) -> Schedule? {
        let resolved: (Int, Int, Int)
        switch edited {
        case .start, .off:
            guard start < off else { return nil }
            let counted = WorkMath.worked(
                from: start, to: off, lunchStart: Self.lunchStart, lunchEnd: Self.lunchEnd
            )
            guard (Self.minimumWork...Self.maximumWork).contains(counted) else { return nil }
            resolved = (start, off, counted)
        case .work:
            guard (Self.minimumWork...Self.maximumWork).contains(work) else { return nil }
            guard let off = WorkMath.clockOut(
                start: start, work: work, lunchStart: Self.lunchStart, lunchEnd: Self.lunchEnd
            ) else { return nil }
            resolved = (start, off, work)
        }
        var copy = self
        copy.startHour = resolved.0 / 3600
        copy.startMinute = (resolved.0 % 3600) / 60
        copy.offHour = resolved.1 / 3600
        copy.offMinute = (resolved.1 % 3600) / 60
        copy.workSeconds = resolved.2
        return copy.isValid ? copy : nil
    }
}

struct DayRecord: Equatable, Codable {
    var day: DayKey
    var clockIn: Int?
    var clockOut: Int?
    /// True when today's clock-in was a make-up backdated to the nominal start.
    var makeup: Bool
    /// Explicit "I'm working overtime" confirmation. Without it earnings
    /// freeze at the scheduled clock-out time even if still clocked in,
    /// so forgetting to clock out does not keep the amount rising.
    var overtimeConfirmed: Bool = false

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

    /// Approved copy group. Only the missed-day rest shows nothing.
    var copyKey: String? {
        switch self {
        case .weekendSleep, .clockedOut: return "clocked_out_weekend"
        case .missedDayRest: return nil
        case .lunch: return "lunch"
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
    var earnedLine: String
    /// Earned amount in currency units (not cents), fractional for live ticking.
    var earnedAmount: Double = 0
    /// Day progress 0...1 for the thin progress bar.
    var progress: Double = 0
    var pill: String
    /// Weekend replaces the two countdowns with this title.
    var weekendTitle: String?
    /// True when today is a user-marked rest day (weekendSleep stage, rest wording).
    var isRestDay: Bool = false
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

    /// Menu bar text: time is HH:MM:SS, money is the currency symbol plus two decimals.
    static func statusBarText(style: StatusBarStyle, now: Int, off: Int, worked: Int, quota: Int, monthlyCents: Int, currency: Currency = .cny) -> String {
        switch style {
        case .untilOff:
            return hms(max(0, off - now))
        case .worked:
            return hms(max(0, worked))
        case .earned:
            let amount = earnedAmount(workedSeconds: Double(worked), quota: quota, monthlyCents: monthlyCents)
            return earnedText(amount: amount, currency: currency)
        }
    }

    /// "8 小时", "7.5 小时", "7 小时 20 分", "30 分钟".
    /// China monthly pay divisor. Daily pay = monthly pay / 21.75.
    static let payDaysPerMonth = 21.75

    /// Counted work today, over the scheduled day (clock-out span minus lunch), times daily pay.
    /// Not clocked in, or no salary, is 0. Lunch is already excluded from `worked`.
    static func earnedCents(worked: Int, quota: Int, monthlyCents: Int) -> Int {
        guard monthlyCents > 0, quota > 0, worked > 0 else { return 0 }
        let raw = Double(monthlyCents) * Double(worked) / (payDaysPerMonth * Double(quota))
        return Int(raw.rounded())
    }

    static func yuanText(_ cents: Int) -> String {
        let sign = cents < 0 ? "-" : ""
        let absolute = abs(cents)
        return String(format: "%@%d.%02d", sign, absolute / 100, absolute % 100)
    }

    /// Earned amount in currency units from fractional worked seconds.
    static func earnedAmount(workedSeconds: Double, quota: Int, monthlyCents: Int) -> Double {
        guard monthlyCents > 0, quota > 0, workedSeconds > 0 else { return 0 }
        return Double(monthlyCents) / 100 * workedSeconds / (payDaysPerMonth * Double(quota))
    }

    /// Two decimals (to the cent): at a typical salary the cent digit
    /// still visibly ticks about once a second. Monospaced fonts keep
    /// the width fixed so nothing jitters.
    static func earnedText(amount: Double, currency: Currency = .cny) -> String {
        String(format: "%@%.2f", currency.symbol, max(0, amount))
    }

    static func earnedLine(worked: Int, quota: Int, monthlyCents: Int, currency: Currency = .cny) -> String {
        let amount = earnedAmount(workedSeconds: Double(worked), quota: quota, monthlyCents: monthlyCents)
        return "今日已赚 \(earnedText(amount: amount, currency: currency))"
    }

    static func amount(_ seconds: Int) -> String {
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        if m == 0 { return "\(h) 小时" }
        if m == 30 && h > 0 { return "\(h).5 小时" }
        if h == 0 { return "\(m) 分钟" }
        return "\(h) 小时 \(m) 分"
    }
}
