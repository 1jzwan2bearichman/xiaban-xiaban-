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

struct ClickAnimation {
    enum Kind {
        case tap
        case makeup
        case pokeSleep
        case pokeRelax
    }

    var started: Date
    var kind: Kind

    func age(_ now: Date) -> TimeInterval { now.timeIntervalSince(started) }

    var duration: TimeInterval {
        switch kind {
        case .tap: return 0.6
        case .makeup: return 1.2
        case .pokeSleep, .pokeRelax: return 1.05
        }
    }
}

private struct PendingMakeup {
    var applyAt: Date
    var record: DayRecord
}

/// A clock action that can still be undone: tapping the blob again (or the
/// menu item) within the window restores the record from before the tap.
private struct LastTap {
    var previous: DayRecord
    var result: DayRecord
    var kind: TapKind
    var at: Date
}

/// What the menu-bar clock item should offer right now.
enum MenuClockAction: Equatable {
    case clockIn
    case makeup
    case clockOut
    case none
}

/// Owns today's record, the visible copy pop, and click animation. The view only reads it.
final class Session {
    let store: AppStore
    let catalog: CopyCatalog
    private(set) var schedule: Schedule
    private(set) var record: DayRecord
    private(set) var presentation: Presentation
    private(set) var pop: CopyPop?
    private(set) var click: ClickAnimation?
    private(set) var stageEnteredAt: Date
    private var announcedStage: Stage?
    private var announcedDay: String?
    private var lastLine: String?
    private var pendingMakeup: PendingMakeup?
    private var lastTap: LastTap?
    /// User-marked rest day, if any. Only matches on that date, so it
    /// expires by itself overnight.
    private(set) var restDay: DayKey?
    static let undoWindow: TimeInterval = 15
    private var popLead: TimeInterval = 0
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
        self.record = store.record(today: moment.dayKey)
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
        self.presentation = StageEngine.present(moment: moment, record: self.record, schedule: self.schedule, restDay: restDay == moment.dayKey)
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
        let rolled = record.rolled(to: moment.dayKey)
        if rolled != record {
            record = rolled
            pendingMakeup = nil
            dirty = true
        }
        if announcedDay != moment.dayKey.storage {
            announcedDay = moment.dayKey.storage
            announcedStage = nil
            dirty = true
        }
        if let pending = pendingMakeup, now >= pending.applyAt {
            record = pending.record
            pendingMakeup = nil
            popLead = 0.15
            dirty = true
        }
        if let click, click.age(now) > click.duration + 0.2 {
            self.click = nil
        }
        if let lastTap, now.timeIntervalSince(lastTap.at) > Self.undoWindow {
            self.lastTap = nil
        }
        if let restDay, restDay != moment.dayKey {
            // Yesterday's rest mark: clear it so the save stays tidy.
            self.restDay = nil
            dirty = true
        }

        let stage = StageEngine.stage(moment: moment, record: record, schedule: schedule, restDay: isRestDay(moment))
        if stage != announcedStage {
            announcedStage = stage
            stageEnteredAt = now
            if schedule.copyRotation,
               let line = catalog.pick(stage: stage, weekday: moment.weekday, avoiding: lastLine) {
                pop = CopyPop(text: line, start: now.addingTimeInterval(popLead))
                lastLine = line
                lastCopyAt = now
            } else {
                pop = nil
            }
            popLead = 0
            dirty = true
        }
        presentation = StageEngine.present(moment: moment, record: record, schedule: schedule, restDay: isRestDay(moment))
        updateCapsuleCopy(now: now, moment: moment, stage: stage)
        if dirty { persist() }
    }

    /// allowUndo is for the blob: a second tap within the window takes back
    /// the clock action instead of toggling again (the classic fat-finger
    /// clock-out). The menu item names its action explicitly, so it must do
    /// exactly that; undo there is its own item.
    func tap(now: Date, allowUndo: Bool = true) {
        if let click, click.age(now) < 0.35 { return }
        if pendingMakeup != nil { return }
        if allowUndo, canUndoTap(now: now), undoLastTap(now: now) { return }
        let moment = Moment(date: now)
        record = record.rolled(to: moment.dayKey)
        let before = record
        let result = StageEngine.tap(moment: moment, record: record, schedule: schedule, restDay: isRestDay(moment))
        switch result.kind {
        case .clockIn, .clockOut:
            record = result.record
            lastTap = LastTap(previous: before, result: result.record, kind: result.kind, at: now)
            click = ClickAnimation(started: now, kind: .tap)
        case .makeup:
            pendingMakeup = PendingMakeup(applyAt: now.addingTimeInterval(0.15), record: result.record)
            lastTap = LastTap(previous: before, result: result.record, kind: result.kind, at: now)
            click = ClickAnimation(started: now, kind: .makeup)
        case .pokeSleep:
            click = ClickAnimation(started: now, kind: .pokeSleep)
        case .pokeRelax:
            click = ClickAnimation(started: now, kind: .pokeRelax)
        }
        tick(now: now)
        showEventCopy(now: now)
        persist()
    }

    /// True while the last clock action can still be taken back. The record
    /// must still be exactly what that tap produced (same day, not superseded),
    /// except a make-up that has not landed yet, which undo simply cancels.
    func canUndoTap(now: Date) -> Bool {
        guard let lastTap else { return false }
        let age = now.timeIntervalSince(lastTap.at)
        guard age >= 0, age <= Self.undoWindow else { return false }
        let today = Moment(date: now).dayKey
        guard lastTap.previous.day == today else { return false }
        if pendingMakeup != nil { return lastTap.kind == .makeup }
        return record.rolled(to: today) == lastTap.result
    }

    /// Shared by the blob tap and the menu item. Returns false when there is
    /// nothing (left) to undo.
    @discardableResult
    func undoLastTap(now: Date) -> Bool {
        guard canUndoTap(now: now), let lastTap else { return false }
        pendingMakeup = nil
        record = lastTap.previous
        self.lastTap = nil
        click = ClickAnimation(started: now, kind: .tap)
        tick(now: now)
        showEventCopy(now: now)
        persist()
        return true
    }

    /// Copy line currently flipping through the capsule, if any.
    var capsuleCopy: CopyPop? { schedule.copyRotation ? pop : nil }

    /// Event line (clock in/out, undo): replaces whatever is showing.
    private func showEventCopy(now: Date) {
        guard schedule.copyRotation else { pop = nil; return }
        let moment = Moment(date: now)
        let stage = StageEngine.stage(moment: moment, record: record, schedule: schedule, restDay: isRestDay(moment))
        if let line = catalog.pick(stage: stage, weekday: moment.weekday, avoiding: lastLine) {
            pop = CopyPop(text: line, start: now)
            lastLine = line
            lastCopyAt = now
        }
    }

    /// Expire the current line; fire the on-the-hour line and the idle
    /// rotation. Stage changes and taps are handled at their call sites.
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

    /// Weekend or a marked rest day: the blob sleeps and clock items disable.
    func isResting(now: Date) -> Bool {
        let moment = Moment(date: now)
        return isRestDay(moment) || !schedule.isWorkday(moment.weekday)
    }

    /// Past clock-out, still clocked in, overtime not yet confirmed:
    /// earnings are frozen; the menu offers to confirm real overtime.
    func canConfirmOvertime(now: Date) -> Bool {
        let moment = Moment(date: now)
        let today = record.rolled(to: moment.dayKey)
        return today.isClockedIn && !today.overtimeConfirmed
            && moment.secondOfDay >= schedule.offSeconds
            && !isResting(now: now)
    }

    var isOvertimeConfirmed: Bool { record.overtimeConfirmed }

    func confirmOvertime(now: Date) {
        let moment = Moment(date: now)
        record = record.rolled(to: moment.dayKey)
        guard record.isClockedIn else { return }
        record.overtimeConfirmed = true
        tick(now: now)
        persist()
    }

    func toggleRestToday(now: Date) {
        let moment = Moment(date: now)
        restDay = isRestDay(moment) ? nil : moment.dayKey
        tick(now: now)
        persist()
    }

    /// Menu-bar fallback clock item, by current stage. Goes through tap(),
    /// so debounce, make-up delay, and undo behave exactly like the blob.
    func menuClockAction(now: Date) -> MenuClockAction {
        let moment = Moment(date: now)
        let stage = StageEngine.stage(
            moment: moment, record: record, schedule: schedule, restDay: isRestDay(moment)
        )
        switch stage {
        case .notClockedIn: return .clockIn
        case .missedDayRest: return .makeup
        case .working, .lunch, .lastHour, .quotaFull, .celebrate, .overdue: return .clockOut
        case .weekendSleep, .clockedOut: return .none
        }
    }

    var statusLine: String { StageEngine.summary(presentation, schedule: schedule) }

    /// Menu bar digits. Time includes seconds. Money carries the currency symbol.
    func statusBarText(at date: Date) -> String {
        let moment = Moment(date: date)
        // Rest days show words, not a countdown to a clock-out that is not
        // happening, whichever style is selected.
        if isRestDay(moment) { return "休息" }
        if !schedule.isWorkday(moment.weekday) { return "周末" }
        let today = record.rolled(to: moment.dayKey)
        if schedule.statusBarStyle == .earned {
            // Fractional + auto-accrual from scheduled start: the amount
            // visibly ticks by the cent even before any punch.
            let seconds = StageEngine.earnedWorkedSeconds(moment: moment, record: today, schedule: schedule)
            let amount = ClockFormat.earnedAmount(
                workedSeconds: seconds, quota: schedule.workSeconds,
                monthlyCents: schedule.monthlySalaryCents
            )
            return ClockFormat.earnedText(amount: amount, currency: schedule.currency)
        }
        let worked = StageEngine.workedSeconds(moment: moment, record: today, schedule: schedule)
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
        // A make-up tap applies 0.15s later for the blink; quitting inside
        // that window must not lose it.
        if let pending = pendingMakeup {
            record = pending.record
            pendingMakeup = nil
            persist()
        }
        store.flush()
    }

    private func persist() {
        store.save(
            schedule: schedule,
            record: record,
            announcedDay: announcedDay,
            announcedStage: announcedStage,
            origin: origin,
            restDay: restDay
        )
    }
}
