import Foundation

/// One time source (Moment) and one progress value drive both the
/// countdown and today's earnings: they start together at the scheduled
/// start, pause together over lunch, and stop together at off time.
/// No clock-in/out, no overtime: past off time both stay frozen.
enum StageEngine {
    static let celebrationSeconds = 10
    static let lastHourSeconds = 3600

    static func stage(moment: Moment, schedule: Schedule, restDay: Bool = false) -> Stage {
        if restDay || !schedule.isWorkday(moment.weekday) { return .weekendSleep }
        let now = moment.secondOfDay
        let off = schedule.offSeconds
        if let start = schedule.nominalStart, now < start { return .beforeWork }
        if now >= off && now < off + celebrationSeconds { return .celebrate }
        if now >= off { return .overdue }
        if now >= Schedule.lunchStart && now < Schedule.lunchEnd { return .lunch }
        if off - now < lastHourSeconds { return .lastHour }
        return .working
    }

    /// End of counted work, clamped to the countdown window [start, off].
    static func countedEnd(now: Double, schedule: Schedule) -> Double {
        min(now, Double(schedule.offSeconds))
    }

    static func workedSeconds(moment: Moment, schedule: Schedule) -> Int {
        Int(earnedWorkedSeconds(moment: moment, schedule: schedule))
    }

    /// The single progress 0...1 behind countdown, earnings and the bar:
    /// counted work elapsed (lunch removed) over the day's quota.
    static func progress(moment: Moment, schedule: Schedule) -> Double {
        guard schedule.workSeconds > 0 else { return 0 }
        return min(1, max(0, earnedWorkedSeconds(moment: moment, schedule: schedule) / Double(schedule.workSeconds)))
    }

    /// Seconds counting toward earnings, fractional for live ticking:
    /// 0 before the scheduled start, elapsed counted work (lunch removed)
    /// during the day, frozen at the full quota after off time.
    static func earnedWorkedSeconds(moment: Moment, schedule: Schedule) -> Double {
        guard let start = schedule.nominalStart else { return 0 }
        let end = countedEnd(now: moment.fractionalSecondOfDay, schedule: schedule)
        return WorkMath.worked(from: Double(start), to: end, lunchStart: Schedule.lunchStart, lunchEnd: Schedule.lunchEnd)
    }

    static func present(moment: Moment, schedule: Schedule, restDay: Bool = false) -> Presentation {
        let stage = stage(moment: moment, schedule: schedule, restDay: restDay)
        let amount = ClockFormat.amount(schedule.workSeconds)
        let worked = workedSeconds(moment: moment, schedule: schedule)
        let now = moment.secondOfDay
        let off = schedule.offSeconds

        if stage == .weekendSleep {
            return Presentation(
                stage: stage, accent: .weekend, pillKind: .solid,
                hoursLabel: "", hoursValue: "", hoursNumeric: false,
                offLabel: "", offValue: "", offNumeric: false,
                workedLine: "", earnedLine: "",
                pill: restDay ? "今天休息" : "周末休息",
                weekendTitle: restDay ? "休息日快乐" : "周末快乐",
                isRestDay: restDay
            )
        }

        let hours: (String, Bool)
        if stage == .beforeWork {
            hours = ("未开始", false)
        } else if worked >= schedule.workSeconds {
            hours = ("已满 \(amount)", false)
        } else {
            let end = Int(countedEnd(now: Double(now), schedule: schedule))
            let remain = WorkMath.wallClock(now: end, need: schedule.workSeconds - worked,
                                             lunchStart: Schedule.lunchStart, lunchEnd: Schedule.lunchEnd)
            hours = (ClockFormat.hms(remain), true)
        }
        // Countdown and earnings share Moment/off: both hit zero/full at off.
        let offField: (String, Bool) = now >= off ? ("00:00:00", true)
            : (ClockFormat.hms(off - now), true)
        let earnedSeconds = earnedWorkedSeconds(moment: moment, schedule: schedule)
        let earnedAmount = ClockFormat.earnedAmount(workedSeconds: earnedSeconds, quota: schedule.workSeconds,
                                                     monthlyCents: schedule.monthlySalaryCents)
        let progress = progress(moment: moment, schedule: schedule)
        return Presentation(
            stage: stage, accent: accent(stage), pillKind: .solid,
            hoursLabel: "距满 \(amount)", hoursValue: hours.0, hoursNumeric: hours.1,
            offLabel: "距 \(schedule.offText) 下班", offValue: offField.0, offNumeric: offField.1,
            workedLine: "今日已上 \(ClockFormat.hm(worked))",
            earnedLine: "今日已赚 \(ClockFormat.earnedText(amount: earnedAmount, currency: schedule.currency))",
            earnedAmount: earnedAmount, progress: progress,
            pill: pillText(stage: stage, schedule: schedule),
            weekendTitle: nil
        )
    }

    static func summary(_ presentation: Presentation, schedule: Schedule) -> String {
        switch presentation.stage {
        case .weekendSleep:
            return presentation.isRestDay ? "今天休息" : "周末休息"
        case .beforeWork:
            return "还没到上班时间 · 距下班 \(presentation.offValue)"
        case .working:
            return "工作中 · \(presentation.hoursLabel) \(presentation.hoursValue) · 距下班 \(presentation.offValue)"
        case .lunch:
            return "午休中 · 工时暂停 · \(presentation.workedLine)"
        case .lastHour:
            return "最后一小时 · \(presentation.hoursLabel) \(presentation.hoursValue) · 距下班 \(presentation.offValue)"
        case .celebrate:
            return "\(schedule.offText) 到点 · 下班啦"
        case .overdue:
            return presentation.pill
        }
    }

    private static func accent(_ stage: Stage) -> Accent {
        switch stage {
        case .weekendSleep: return .weekend
        case .beforeWork: return .beforeWork
        case .celebrate: return .celebrate
        case .overdue: return .overdue
        case .lunch: return .lunch
        case .lastHour: return .lastHour
        case .working: return .working
        }
    }

    private static func pillText(stage: Stage, schedule: Schedule) -> String {
        switch stage {
        case .weekendSleep: return "休息中"
        case .beforeWork: return "\(ClockFormat.hm(schedule.nominalStart ?? 0)) 上班"
        case .celebrate: return "\(schedule.offText) 到点 · 下班啦"
        case .overdue:
            return "\(schedule.offText) 已过 · 金额已停"
        case .lunch: return "午休中 · 工时暂停"
        case .lastHour, .working:
            return "工作中 · \(ClockFormat.hm(schedule.nominalStart ?? 0)) 上班"
        }
    }
}
