import Foundation

struct CopyPop {
    var text: String
    var start: Date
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
    private var popLead: TimeInterval = 0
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
        self.stageEnteredAt = now
        self.presentation = StageEngine.present(moment: moment, record: self.record, schedule: self.schedule)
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

        let stage = StageEngine.stage(moment: moment, record: record, schedule: schedule)
        if stage != announcedStage {
            announcedStage = stage
            stageEnteredAt = now
            if let line = catalog.pick(stage: stage, weekday: moment.weekday, avoiding: lastLine) {
                pop = CopyPop(text: line, start: now.addingTimeInterval(popLead))
                lastLine = line
            } else {
                pop = nil
            }
            popLead = 0
            dirty = true
        }
        presentation = StageEngine.present(moment: moment, record: record, schedule: schedule)
        if dirty { persist() }
    }

    func tap(now: Date) {
        if let click, click.age(now) < 0.35 { return }
        if pendingMakeup != nil { return }
        let moment = Moment(date: now)
        record = record.rolled(to: moment.dayKey)
        let result = StageEngine.tap(moment: moment, record: record, schedule: schedule)
        switch result.kind {
        case .clockIn, .clockOut:
            record = result.record
            click = ClickAnimation(started: now, kind: .tap)
        case .makeup:
            pendingMakeup = PendingMakeup(applyAt: now.addingTimeInterval(0.15), record: result.record)
            click = ClickAnimation(started: now, kind: .makeup)
        case .pokeSleep:
            click = ClickAnimation(started: now, kind: .pokeSleep)
        case .pokeRelax:
            click = ClickAnimation(started: now, kind: .pokeRelax)
        }
        tick(now: now)
        persist()
    }

    var statusLine: String { StageEngine.summary(presentation, schedule: schedule) }

    /// Menu bar digits. Time includes seconds. Money has no currency mark.
    func statusBarText(at date: Date) -> String {
        let moment = Moment(date: date)
        let today = record.rolled(to: moment.dayKey)
        let worked = StageEngine.workedSeconds(moment: moment, record: today, schedule: schedule)
        return ClockFormat.statusBarText(
            style: schedule.statusBarStyle,
            now: moment.secondOfDay,
            off: schedule.offSeconds,
            worked: today.clockIn == nil ? 0 : worked,
            quota: schedule.workSeconds,
            monthlyCents: schedule.monthlySalaryCents
        )
    }

    func flush() {
        store.flush()
    }

    private func persist() {
        store.save(
            schedule: schedule,
            record: record,
            announcedDay: announcedDay,
            announcedStage: announcedStage,
            origin: origin
        )
    }
}
