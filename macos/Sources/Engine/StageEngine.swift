import Foundation

enum TapKind: Equatable {
    case clockIn
    case clockOut
    case makeup
    case pokeSleep
    case pokeRelax
}

struct TapResult: Equatable {
    var record: DayRecord
    var kind: TapKind
}

/// Stage order is the v2.3 table: first match wins.
enum StageEngine {
    static let celebrationSeconds = 10
    static let lastHourSeconds = 3600

    static func stage(moment: Moment, record raw: DayRecord, schedule: Schedule, restDay: Bool = false) -> Stage {
        let record = raw.rolled(to: moment.dayKey)
        if restDay || !schedule.isWorkday(moment.weekday) { return .weekendSleep }
        if record.isClockedOut { return .clockedOut }

        let now = moment.secondOfDay
        let off = schedule.offSeconds
        if !record.isClockedIn && now >= off { return .missedDayRest }
        if !record.isClockedIn { return .notClockedIn }

        // Make-up after clock-out time skips the 10-second celebration and goes straight to surprise.
        if now >= off && !record.makeup && now < off + celebrationSeconds { return .celebrate }
        if now >= off { return .overdue }

        let worked = workedSeconds(moment: moment, record: record, schedule: schedule)
        if worked >= schedule.workSeconds { return .quotaFull }
        if now >= Schedule.lunchStart && now < Schedule.lunchEnd { return .lunch }

        let need = schedule.workSeconds - worked
        let hoursRemain = WorkMath.wallClock(
            now: now, need: need, lunchStart: Schedule.lunchStart, lunchEnd: Schedule.lunchEnd
        )
        let offRemain = off - now
        if hoursRemain < lastHourSeconds || offRemain < lastHourSeconds { return .lastHour }
        return .working
    }

    static func workedSeconds(moment: Moment, record raw: DayRecord, schedule: Schedule) -> Int {
        let record = raw.rolled(to: moment.dayKey)
        guard let start = record.clockIn else { return 0 }
        let end = record.clockOut ?? moment.secondOfDay
        return WorkMath.worked(
            from: start, to: end, lunchStart: Schedule.lunchStart, lunchEnd: Schedule.lunchEnd
        )
    }

    /// Seconds that count toward earnings, fractional for live ticking.
    /// Clocked in: actual span (overtime keeps counting, clock-out freezes).
    /// Not clocked in: auto-accrue from the scheduled start until clock-out
    /// time, so setting a salary shows a moving amount without requiring a
    /// punch first -- previously this was hard-zero and looked broken.
    static func earnedWorkedSeconds(moment: Moment, record raw: DayRecord, schedule: Schedule) -> Double {
        let record = raw.rolled(to: moment.dayKey)
        if let start = record.clockIn {
            let end = record.clockOut.map(Double.init) ?? moment.fractionalSecondOfDay
            return WorkMath.worked(from: Double(start), to: end, lunchStart: Schedule.lunchStart, lunchEnd: Schedule.lunchEnd)
        }
        guard let start = schedule.nominalStart else { return 0 }
        let end = min(moment.fractionalSecondOfDay, Double(schedule.offSeconds))
        return WorkMath.worked(from: Double(start), to: end, lunchStart: Schedule.lunchStart, lunchEnd: Schedule.lunchEnd)
    }

    static func present(moment: Moment, record raw: DayRecord, schedule: Schedule, restDay: Bool = false) -> Presentation {
        let record = raw.rolled(to: moment.dayKey)
        let stage = stage(moment: moment, record: record, schedule: schedule, restDay: restDay)
        let amount = ClockFormat.amount(schedule.workSeconds)
        let worked = workedSeconds(moment: moment, record: record, schedule: schedule)
        let now = moment.secondOfDay
        let off = schedule.offSeconds

        if stage == .weekendSleep {
            return Presentation(
                stage: stage,
                accent: .weekend,
                pillKind: .solid,
                hoursLabel: "",
                hoursValue: "",
                hoursNumeric: false,
                offLabel: "",
                offValue: "",
                offNumeric: false,
                workedLine: "",
                earnedLine: "",
                pill: restDay ? "今天休息 · 不用打卡" : "周末 · 不用打卡",
                weekendTitle: restDay ? "休息日快乐" : "周末快乐",
                isRestDay: restDay
            )
        }

        let hours: (String, Bool)
        if record.clockIn == nil {
            hours = ("未开始", false)
        } else if worked >= schedule.workSeconds {
            hours = ("已满 \(amount)", false)
        } else {
            let end = record.clockOut ?? now
            let need = schedule.workSeconds - worked
            let remain = WorkMath.wallClock(
                now: end, need: need, lunchStart: Schedule.lunchStart, lunchEnd: Schedule.lunchEnd
            )
            hours = (ClockFormat.hms(remain), true)
        }

        let offField: (String, Bool)
        if now >= off {
            if stage == .celebrate || (stage == .overdue && !record.makeup) {
                // v2.2 overview: the countdown sits on 00:00:00 while still clocked in.
                offField = ("00:00:00", true)
            } else {
                // Clocked out, never clocked in, and the v2.3 make-up result say 已到点.
                offField = ("已到点", false)
            }
        } else {
            offField = (ClockFormat.hms(off - now), true)
        }

        let pill = pillText(stage: stage, record: record, schedule: schedule, amount: amount)
        let earnedSeconds = earnedWorkedSeconds(moment: moment, record: record, schedule: schedule)
        let earnedAmount = ClockFormat.earnedAmount(
            workedSeconds: earnedSeconds, quota: schedule.workSeconds,
            monthlyCents: schedule.monthlySalaryCents
        )
        let progress = schedule.workSeconds > 0
            ? min(1, max(0, earnedSeconds / Double(schedule.workSeconds))) : 0
        return Presentation(
            stage: stage,
            accent: accent(stage),
            pillKind: pillKind(stage),
            hoursLabel: "距满 \(amount)",
            hoursValue: hours.0,
            hoursNumeric: hours.1,
            offLabel: "距 \(schedule.offText) 下班",
            offValue: offField.0,
            offNumeric: offField.1,
            workedLine: "今日已上 \(ClockFormat.hm(worked))",
            earnedLine: "今日已赚 \(ClockFormat.earnedText(amount: earnedAmount, currency: schedule.currency))",
            earnedAmount: earnedAmount,
            progress: progress,
            pill: pill,
            weekendTitle: nil
        )
    }

    static func tap(moment: Moment, record raw: DayRecord, schedule: Schedule, restDay: Bool = false) -> TapResult {
        let record = raw.rolled(to: moment.dayKey)
        let current = stage(moment: moment, record: record, schedule: schedule, restDay: restDay)
        switch current {
        case .notClockedIn:
            var next = record
            next.clockIn = moment.secondOfDay
            next.clockOut = nil
            next.makeup = false
            return TapResult(record: next, kind: .clockIn)
        case .missedDayRest:
            var next = record
            next.clockIn = schedule.nominalStart ?? schedule.offSeconds
            next.clockOut = nil
            next.makeup = true
            return TapResult(record: next, kind: .makeup)
        case .working, .lunch, .lastHour, .quotaFull, .celebrate, .overdue:
            var next = record
            next.clockOut = moment.secondOfDay
            return TapResult(record: next, kind: .clockOut)
        case .clockedOut:
            return TapResult(record: record, kind: .pokeRelax)
        case .weekendSleep:
            return TapResult(record: record, kind: .pokeSleep)
        }
    }

    static func summary(_ presentation: Presentation, schedule: Schedule) -> String {
        switch presentation.stage {
        case .weekendSleep:
            return presentation.isRestDay ? "今天休息 · 团子在睡觉" : "周末 · 团子在睡觉"
        case .notClockedIn:
            return "还没打上班卡 · 距下班 \(presentation.offValue)"
        case .missedDayRest:
            return "未打卡 · 已过下班时间"
        case .working:
            return "工作中 · \(presentation.hoursLabel) \(presentation.hoursValue) · 距下班 \(presentation.offValue)"
        case .lunch:
            return "午休中 · 工时暂停 · \(presentation.workedLine)"
        case .lastHour:
            return "最后一小时 · \(presentation.hoursLabel) \(presentation.hoursValue) · 距下班 \(presentation.offValue)"
        case .quotaFull:
            return "\(presentation.hoursValue) · 距下班 \(presentation.offValue)"
        case .celebrate:
            return "\(schedule.offText) 到点 · 开心一下"
        case .overdue:
            return "已过下班时间 · 还没打下班卡"
        case .clockedOut:
            return presentation.pill
        }
    }

    private static func accent(_ stage: Stage) -> Accent {
        switch stage {
        case .weekendSleep: return .weekend
        case .clockedOut: return .clockedOut
        case .missedDayRest: return .rest
        case .notClockedIn: return .notIn
        case .celebrate: return .celebrate
        case .overdue: return .overdue
        case .quotaFull: return .quota
        case .lunch: return .lunch
        case .lastHour: return .lastHour
        case .working: return .working
        }
    }

    private static func pillKind(_ stage: Stage) -> PillKind {
        switch stage {
        case .notClockedIn, .missedDayRest: return .dashed
        case .clockedOut: return .check
        default: return .solid
        }
    }

    private static func pillText(stage: Stage, record: DayRecord, schedule: Schedule, amount: String) -> String {
        switch stage {
        case .weekendSleep:
            return "周末 · 不用打卡"
        case .clockedOut:
            return "已打下班卡 \(ClockFormat.hm(record.clockOut ?? 0))"
        case .missedDayRest:
            return "未打卡 · 已过 \(schedule.offText)"
        case .notClockedIn:
            return "未打卡"
        case .celebrate:
            return "\(schedule.offText) 到点 · 未打下班卡"
        case .overdue:
            return "\(schedule.offText) 已过 · 未打下班卡"
        case .quotaFull:
            return "已满 \(amount) · 未打下班卡"
        case .lunch:
            return "午休中 · 工时暂停"
        case .lastHour, .working:
            return "工作中 · \(ClockFormat.hm(record.clockIn ?? 0)) 上班"
        }
    }
}
