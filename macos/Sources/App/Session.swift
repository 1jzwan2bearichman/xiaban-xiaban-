import Foundation

struct CopyPop {
    var text: String
    var start: Date
}

/// Capsule copy rotation timing: flip in, hold, flip back to the countdown.
enum CapsuleCopyTiming {
    static let transition: TimeInterval = 0.35
    static let hold: TimeInterval = 2.8
    static var total: TimeInterval { transition * 2 + hold }
    /// Idle rotation cadence when nothing happens. Events pre-empt it.
    static let interval: TimeInterval = 5 * 60
}

/// Owns the schedule state and the visible copy pop. The view only reads it.
final class Session {
    let store: AppStore
    let catalog: CopyCatalog
    private(set) var schedule: Schedule
    private(set) var presentation: Presentation
    private(set) var pop: CopyPop?
    private(set) var stageEnteredAt: Date
    private var announcedStage: Stage?
    private var announcedDay: String?
    private var lastLine: String?
    /// User-marked rest day, if any. Only matches on that date, so it
    /// expires by itself overnight.
    private(set) var restDay: DayKey?
    /// Last time a copy line was shown (event or idle rotation).
    private var lastCopyAt: Date
    /// Hour-of-day last announced, for the on-the-hour line.
    private var lastHourMark: Int?
    private var origin: (x: Double, y: Double)?

    init(store: AppStore, catalog: CopyCatalog, now: Date = Date()) {
        self.store = store
        self.catalog = catalog
        let moment = Moment(date: now)
        self.schedule = store.schedule
        self.announcedDay = store.state.announcedDay
        if store.state.announcedDay == moment.dayKey.storage,
           let raw = store.state.announcedStage {
            self.announcedStage = Stage(rawValue: raw)
        }
        if let x = store.state.originX, let y = store.state.originY {
            self.origin = (x, y)
        }
        self.restDay = store.state.restDay.flatMap(DayKey.init(storage:))
        self.stageEnteredAt = now
        // First idle line about a minute after launch, so the feature is
        // discoverable without waiting a full interval.
        self.lastCopyAt = now.addingTimeInterval(-(CapsuleCopyTiming.interval - 60))
        self.presentation = StageEngine.present(moment: moment, schedule: self.schedule, restDay: restDay == moment.dayKey)
        tick(now: now)
    }

    func savedOrigin() -> (x: Double, y: Double)? { origin }

    func setOrigin(x: Double, y: Double) {
        origin = (x, y)
        persist()
    }

    func updateSchedule(_ schedule: Schedule) {
        guard schedule.isValid else { return }
        self.schedule = schedule
        tick(now: Date())
        // tick() only persists on a stage/day change, so a settings edit made
        // mid-stage would otherwise stay in memory and be lost on relaunch.
        persist()
    }

    func tick(now: Date) {
        let moment = Moment(date: now)
        var dirty = false
        if announcedDay != moment.dayKey.storage {
            announcedDay = moment.dayKey.storage
            announcedStage = nil
            dirty = true
        }
        if let restDay, restDay != moment.dayKey {
            // Yesterday's rest mark: clear it so the save stays tidy.
            self.restDay = nil
            dirty = true
        }

        let stage = StageEngine.stage(moment: moment, schedule: schedule, restDay: isRestDay(moment))
        if stage != announcedStage {
            announcedStage = stage
            stageEnteredAt = now
            if schedule.copyRotation,
               let line = catalog.pick(stage: stage, weekday: moment.weekday, avoiding: lastLine) {
                pop = CopyPop(text: line, start: now)
                lastLine = line
                lastCopyAt = now
            } else {
                pop = nil
            }
            dirty = true
        }
        presentation = StageEngine.present(moment: moment, schedule: schedule, restDay: isRestDay(moment))
        updateCapsuleCopy(now: now, moment: moment, stage: stage)
        if dirty { persist() }
    }

    /// Copy line currently flipping through the capsule, if any.
    var capsuleCopy: CopyPop? { schedule.copyRotation ? pop : nil }

    /// Expire the current line; fire the on-the-hour line and the idle
    /// rotation. Stage changes are handled in tick.
    private func updateCapsuleCopy(now: Date, moment: Moment, stage: Stage) {
        if let pop, now.timeIntervalSince(pop.start) > CapsuleCopyTiming.total {
            self.pop = nil
        }
        guard schedule.copyRotation else { pop = nil; return }
        let hour = moment.secondOfDay / 3600
        let onTheHour = lastHourMark != nil && lastHourMark != hour && moment.secondOfDay % 3600 < 60
        lastHourMark = hour
        guard pop == nil else { return }
        let idleDue = now.timeIntervalSince(lastCopyAt) >= CapsuleCopyTiming.interval
        guard onTheHour || idleDue else { return }
        if let line = catalog.pick(stage: stage, weekday: moment.weekday, avoiding: lastLine) {
            pop = CopyPop(text: line, start: now)
            lastLine = line
            lastCopyAt = now
        } else if idleDue {
            // Stage has no lines (missed-day rest): retry next interval.
            lastCopyAt = now
        }
    }

    func isRestDay(_ moment: Moment) -> Bool { restDay == moment.dayKey }

    /// Weekend or a marked rest day.
    func isResting(now: Date) -> Bool {
        let moment = Moment(date: now)
        return isRestDay(moment) || !schedule.isWorkday(moment.weekday)
    }

    func toggleRestToday(now: Date) {
        let moment = Moment(date: now)
        restDay = isRestDay(moment) ? nil : moment.dayKey
        tick(now: now)
        persist()
    }

    var statusLine: String { StageEngine.summary(presentation, schedule: schedule) }

    /// Menu bar digits. Time includes seconds. Money carries the currency symbol.
    func statusBarText(at date: Date) -> String {
        let moment = Moment(date: date)
        // Rest days show words, not a countdown to an off time that is not
        // happening, whichever style is selected.
        if isRestDay(moment) { return "休息" }
        if !schedule.isWorkday(moment.weekday) { return "周末" }
        if schedule.statusBarStyle == .earned {
            // Fractional accrual from the scheduled start: the amount
            // visibly ticks by the cent, same time source as countdown.
            let seconds = StageEngine.earnedWorkedSeconds(moment: moment, schedule: schedule)
            let amount = ClockFormat.earnedAmount(
                workedSeconds: seconds, quota: schedule.workSeconds,
                monthlyCents: schedule.monthlySalaryCents
            )
            return ClockFormat.earnedText(amount: amount, currency: schedule.currency)
        }
        let worked = StageEngine.workedSeconds(moment: moment, schedule: schedule)
        return ClockFormat.statusBarText(
            style: schedule.statusBarStyle,
            now: moment.secondOfDay,
            off: schedule.offSeconds,
            worked: worked,
            quota: schedule.workSeconds,
            monthlyCents: schedule.monthlySalaryCents,
            currency: schedule.currency
        )
    }

    /// VoiceOver label matching statusBarText, including rest wording.
    func statusBarAccessibilityLabel(clock: String, at date: Date) -> String {
        let moment = Moment(date: date)
        if isRestDay(moment) { return "今天休息" }
        if !schedule.isWorkday(moment.weekday) { return "周末休息" }
        switch schedule.statusBarStyle {
        case .untilOff: return "距下班 \(clock)"
        case .worked: return "已上班 \(clock)"
        case .earned: return "今日已赚 \(clock)"
        }
    }

    func flush() {
        store.flush()
    }

    private func persist() {
        store.save(
            schedule: schedule,
            announcedDay: announcedDay,
            announcedStage: announcedStage,
            origin: origin,
            restDay: restDay
        )
    }
}
