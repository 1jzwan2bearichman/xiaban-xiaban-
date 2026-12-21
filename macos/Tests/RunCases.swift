import Foundation

// Same cases as macos/Tests/test_engine.py. The build script runs this on a Mac
// before packaging the app. Expectations are the v2.2 overview and v2.3 make-up flow.

private var failures = 0

private func expect(_ condition: Bool, _ message: String) {
    if !condition {
        failures += 1
        fputs("FAIL \(message)\n", stderr)
    }
}

private func clock(_ text: String) -> Int {
    let parts = text.split(separator: ":").map { Int($0)! }
    if parts.count == 2 { return parts[0] * 3600 + parts[1] * 60 }
    return parts[0] * 3600 + parts[1] * 60 + parts[2]
}

private func moment(_ weekday: Int, _ time: String) -> Moment {
    Moment(year: 2026, month: 12, day: 10, weekday: weekday, secondOfDay: clock(time))
}

private func record(_ inn: String? = nil, _ out: String? = nil, makeup: Bool = false, overtime: Bool = false) -> DayRecord {
    DayRecord(
        day: DayKey(year: 2026, month: 12, day: 10),
        clockIn: inn.map(clock),
        clockOut: out.map(clock),
        makeup: makeup,
        overtimeConfirmed: overtime
    )
}

private func schedule(_ off: String, _ work: String) -> Schedule {
    let offSeconds = clock(off)
    return Schedule(
        offHour: offSeconds / 3600,
        offMinute: (offSeconds % 3600) / 60,
        workSeconds: clock(work)
    )
}

private let standard = Schedule.default

private func show(_ weekday: Int, _ time: String, inn: String? = nil, out: String? = nil, makeup: Bool = false, rules: Schedule = standard) -> Presentation {
    StageEngine.present(moment: moment(weekday, time), record: record(inn, out, makeup: makeup), schedule: rules)
}

private func checkNominal() {
    expect(standard.nominalStart == clock("09:30"), "default start should be 09:30")
    expect(standard.isValid, "default schedule is valid")
    expect(WorkMath.nominalStart(off: clock("17:00"), work: clock("8:00"), lunchStart: Schedule.lunchStart, lunchEnd: Schedule.lunchEnd) == clock("08:00"), "17:00 / 8h starts at 08:00")
    expect(WorkMath.nominalStart(off: clock("19:00"), work: clock("8:00"), lunchStart: Schedule.lunchStart, lunchEnd: Schedule.lunchEnd) == clock("10:00"), "19:00 / 8h starts at 10:00")
    expect(WorkMath.nominalStart(off: clock("18:30"), work: clock("7:00"), lunchStart: Schedule.lunchStart, lunchEnd: Schedule.lunchEnd) == clock("10:30"), "18:30 / 7h starts at 10:30")
    expect(WorkMath.nominalStart(off: clock("18:30"), work: clock("9:00"), lunchStart: Schedule.lunchStart, lunchEnd: Schedule.lunchEnd) == clock("08:30"), "18:30 / 9h starts at 08:30")
    expect(WorkMath.nominalStart(off: clock("12:30"), work: clock("2:00"), lunchStart: Schedule.lunchStart, lunchEnd: Schedule.lunchEnd) == clock("10:00"), "12:30 / 2h starts at 10:00")
    expect(WorkMath.nominalStart(off: clock("11:00"), work: clock("2:00"), lunchStart: Schedule.lunchStart, lunchEnd: Schedule.lunchEnd) == clock("09:00"), "11:00 / 2h starts at 09:00")
    expect(WorkMath.nominalStart(off: clock("07:00"), work: clock("8:00"), lunchStart: Schedule.lunchStart, lunchEnd: Schedule.lunchEnd) == nil, "07:00 / 8h does not fit")
    let bad = Schedule(offHour: 7, offMinute: 0, workSeconds: 8 * 3600)
    expect(!bad.isValid, "impossible schedule is rejected")
}

private func checkMockup() {
    let idle = show(3, "09:10:00")
    expect(idle.stage == .notClockedIn && idle.hoursValue == "未开始" && idle.offValue == "09:20:00", "09:10 not clocked in")
    expect(idle.workedLine == "今日已上 00:00" && idle.pill == "未打卡", "09:10 labels")
    expect(idle.hoursLabel == "距满 8 小时" && idle.offLabel == "距 18:30 下班", "default labels")

    let working = show(3, "15:12:00", inn: "08:45:00")
    expect(working.stage == .working && working.hoursValue == "02:33:00" && working.offValue == "03:18:00", "15:12 countdown")
    expect(working.workedLine == "今日已上 05:27" && working.pill == "工作中 · 08:45 上班", "15:12 worked")

    let lunch = show(3, "12:30:00", inn: "08:45:00")
    expect(lunch.stage == .lunch && lunch.hoursValue == "05:15:00" && lunch.offValue == "06:00:00", "12:30 lunch")
    expect(lunch.workedLine == "今日已上 03:15" && lunch.pill == "午休中 · 工时暂停" && lunch.stage.copyKey == nil, "lunch has no copy")
    let lunchLater = show(3, "12:45:00", inn: "08:45:00")
    expect(lunchLater.workedLine == "今日已上 03:15", "lunch pauses worked time")

    let last = show(3, "17:35:00", inn: "08:45:00")
    expect(last.stage == .lastHour && last.hoursValue == "00:10:00" && last.offValue == "00:55:00", "17:35 last hour")
    expect(last.workedLine == "今日已上 07:50", "17:35 worked")
    expect(show(3, "17:40:00", inn: "17:40:00").stage == .lastHour, "off time under an hour is last hour")
    let boundary = show(3, "17:30:00", inn: "09:30:00")
    expect(boundary.stage == .working && boundary.hoursValue == "01:00:00" && boundary.offValue == "01:00:00", "exactly one hour is not last hour yet")
    expect(boundary.workedLine == "今日已上 07:00", "17:30 worked")

    let full = show(3, "17:52:00", inn: "08:45:00")
    expect(full.stage == .quotaFull && full.hoursValue == "已满 8 小时" && full.offValue == "00:38:00", "17:52 quota")
    expect(full.workedLine == "今日已上 08:07" && full.pill == "已满 8 小时 · 未打下班卡", "17:52 labels")
    expect(full.stage.copyKey == "eight_hours_done", "quota uses the eight-hour copy")

    let bell = show(3, "18:30:00", inn: "08:45:00")
    expect(bell.stage == .celebrate && bell.offValue == "00:00:00" && bell.workedLine == "今日已上 08:45", "18:30 celebration")
    expect(bell.pill == "18:30 到点 · 未打下班卡" && bell.stage.copyKey == "offwork", "celebration copy")
    expect(show(3, "18:30:09", inn: "08:45:00").stage == .celebrate, "celebration lasts 10 seconds")
    expect(show(3, "18:30:10", inn: "08:45:00").stage == .overdue, "celebration ends at 10 seconds")
    let overdue = show(3, "18:40:00", inn: "08:45:00")
    expect(overdue.stage == .overdue && overdue.offValue == "00:00:00" && overdue.workedLine == "今日已上 08:45", "18:40 frozen at clock-out time")
    expect(overdue.pill == "18:30 已过 · 金额已停" && overdue.stage.copyKey == "eight_hours_done", "overdue copy")

    let done = show(3, "18:36:00", inn: "08:45:00", out: "18:32:00")
    expect(done.stage == .clockedOut && done.hoursValue == "已满 8 小时" && done.offValue == "已到点", "clocked out")
    expect(done.workedLine == "今日已上 08:45" && done.pill == "已打下班卡 18:32", "clocked out labels frozen without overtime")

    let rest = show(3, "18:40:00")
    expect(rest.stage == .missedDayRest && rest.hoursValue == "未开始" && rest.offValue == "已到点", "missed day")
    expect(rest.pill == "未打卡 · 已过 18:30" && rest.stage.copyKey == nil, "missed day has no copy")

    let weekend = show(6, "11:00:00", inn: "09:00:00")
    expect(weekend.stage == .weekendSleep && weekend.weekendTitle == "周末快乐" && weekend.pill == "周末 · 不用打卡", "saturday")
    expect(show(7, "18:40:00").stage == .weekendSleep, "sunday")
}

private func checkMakeupAndSettings() {
    let atBell = show(3, "18:30:00", inn: "09:30:00", makeup: true)
    expect(atBell.stage == .overdue && atBell.offValue == "已到点" && atBell.workedLine == "今日已上 08:00", "make-up at 18:30")
    expect(atBell.hoursValue == "已满 8 小时" && atBell.pill == "18:30 已过 · 金额已停", "make-up pill")
    let later = show(3, "18:40:00", inn: "09:30:00", makeup: true)
    expect(later.workedLine == "今日已上 08:00" && later.offValue == "已到点", "make-up frozen after the bell")

    let makeup = StageEngine.tap(moment: moment(3, "18:40:00"), record: record(), schedule: standard)
    expect(makeup.kind == .makeup && makeup.record.clockIn == clock("09:30") && makeup.record.makeup, "tap on rest backdates to 09:30")
    let out = StageEngine.tap(moment: moment(3, "18:41:00"), record: makeup.record, schedule: standard)
    expect(out.kind == .clockOut && out.record.clockOut == clock("18:41:00"), "next tap clocks out")

    let custom = schedule("17:00", "7:30")
    expect(custom.isValid && custom.nominalStart == clock("08:30"), "17:00 / 7.5h starts at 08:30")
    let customView = show(3, "16:10:00", inn: "08:30:00", rules: custom)
    expect(customView.hoursLabel == "距满 7.5 小时" && customView.offLabel == "距 17:00 下班", "custom labels")
    expect(customView.workedLine == "今日已上 06:40" && customView.hoursValue == "00:50:00" && customView.stage == .lastHour, "custom countdown")

    expect(StageEngine.tap(moment: moment(3, "09:10:00"), record: record(), schedule: standard).kind == .clockIn, "tap clocks in")
    expect(StageEngine.tap(moment: moment(3, "15:12:00"), record: record("08:45:00"), schedule: standard).kind == .clockOut, "tap clocks out")
    expect(StageEngine.tap(moment: moment(3, "18:36:00"), record: record("08:45:00", "18:32:00"), schedule: standard).kind == .pokeRelax, "tap after clock-out is a poke")
    expect(StageEngine.tap(moment: moment(6, "11:00:00"), record: record(), schedule: standard).kind == .pokeSleep, "weekend tap is a poke")
    let restDay = StageEngine.present(moment: moment(3, "10:00:00"), record: record(), schedule: standard, restDay: true)
    expect(restDay.stage == .weekendSleep && restDay.isRestDay && restDay.weekendTitle == "休息日快乐" && restDay.pill == "今天休息 · 不用打卡", "marked rest day sleeps like weekend")
    expect(StageEngine.summary(restDay, schedule: standard) == "今天休息 · 团子在睡觉", "rest day summary")
    expect(StageEngine.tap(moment: moment(3, "10:00:00"), record: record(), schedule: standard, restDay: true).kind == .pokeSleep, "rest day tap is a poke, not a clock-in")

    let yesterday = DayRecord(day: DayKey(year: 2026, month: 12, day: 9), clockIn: clock("22:00"), clockOut: nil, makeup: false)
    let rolled = yesterday.rolled(to: DayKey(year: 2026, month: 12, day: 10))
    expect(rolled.clockIn == nil && !rolled.makeup, "midnight drops an open shift")
    let fresh = StageEngine.present(moment: moment(4, "09:00:00"), record: yesterday, schedule: standard)
    expect(fresh.stage == .notClockedIn && fresh.workedLine == "今日已上 00:00", "next morning starts over")

    let early = show(3, "15:10:00", inn: "08:45:00", out: "15:00:00")
    expect(early.stage == .clockedOut && early.workedLine == "今日已上 05:15" && early.hoursValue == "02:45:00" && early.offValue == "03:20:00", "early clock-out freezes the quota")

    expect(show(3, "12:30:00").stage == .notClockedIn, "lunch requires a clock-in")
    let short = schedule("18:30", "3:00")
    expect(show(3, "12:30:00", inn: "08:00:00", rules: short).stage == .quotaFull, "full quota wins over lunch")
    expect(WorkMath.wallClock(now: clock("11:50:00"), need: clock("0:30"), lunchStart: Schedule.lunchStart, lunchEnd: Schedule.lunchEnd) == clock("1:30"), "future lunch is waited out")

    let laterStart = Schedule.default.applying(start: clock("10:00"), off: clock("18:30"), work: 0, edited: .start)
    expect(laterStart?.nominalStart == clock("10:00") && laterStart?.offText == "18:30" && laterStart?.workSeconds == clock("7:30"), "moving the start keeps clock-out")
    let longerDay = laterStart?.applying(start: clock("10:00"), off: 0, work: clock("8:00"), edited: .work)
    expect(longerDay?.nominalStart == clock("10:00") && longerDay?.offText == "19:00" && longerDay?.workSeconds == clock("8:00"), "editing the quota moves clock-out")
    let earlierOff = Schedule.default.applying(start: clock("09:30"), off: clock("17:00"), work: 0, edited: .off)
    expect(earlierOff?.nominalStart == clock("09:30") && earlierOff?.workSeconds == clock("6:30"), "moving clock-out keeps the start")
    expect(Schedule.default.applying(start: clock("19:00"), off: clock("18:30"), work: 0, edited: .start) == nil, "start after clock-out is rejected")
    expect(Schedule.default.applying(start: clock("20:00"), off: 0, work: clock("8:00"), edited: .work) == nil, "a quota past midnight is rejected")
    expect(WorkMath.clockOut(start: clock("09:30"), work: clock("8:00"), lunchStart: Schedule.lunchStart, lunchEnd: Schedule.lunchEnd) == clock("18:30"), "default day still ends at 18:30")
    if let longerDay {
        let makeup = StageEngine.tap(moment: moment(3, "19:40:00"), record: record(), schedule: longerDay)
        expect(makeup.kind == .makeup && makeup.record.clockIn == clock("10:00"), "make-up uses the chosen start")
    } else {
        expect(false, "8 hours from 10:00 should be a valid day")
    }
    expect(show(3, "12:40:00", inn: "12:15:00").workedLine == "今日已上 00:00", "clock-in during lunch accrues nothing")
    expect(show(3, "14:00:00", inn: "12:15:00").workedLine == "今日已上 01:00", "work resumes after lunch")
}

private func checkCopy() {
    let path = CommandLine.arguments.dropFirst().first ?? "copy/copy.json"
    guard let catalog = CopyCatalog.load(from: URL(fileURLWithPath: path)) else {
        expect(false, "could not load \(path)")
        return
    }
    expect(catalog.pool(stage: .working, weekday: 3).first == "还早呢，先把手上的活儿理一理。", "early copy")
    expect(catalog.pool(stage: .lastHour, weekday: 3).first == "最后一小时，眼睛已经开始往门口瞟了。", "last-hour copy")
    expect(catalog.pool(stage: .quotaFull, weekday: 3).first == "八小时满了，钟却还不放人。", "quota copy")
    expect(catalog.pool(stage: .overdue, weekday: 3).contains("八小时满了，钟却还不放人。"), "overdue shares the quota copy")
    expect(catalog.pool(stage: .celebrate, weekday: 3).first == "18:30，下班！今天辛苦啦。", "celebration copy")
    expect(catalog.pool(stage: .clockedOut, weekday: 3).first == "已下班，团子先躺为敬。", "clocked-out copy")
    expect(catalog.pool(stage: .notClockedIn, weekday: 3).first == "上班卡还没打哦，先戳一下。", "not-clocked-in copy")
    let monday = catalog.pool(stage: .working, weekday: 1)
    expect(monday.contains("周一嘛，慢慢进入状态。"), "Monday egg is in the early pool")
    expect(catalog.pool(stage: .working, weekday: 5).contains("周五了，胜利就在今晚。"), "Friday egg")
    expect(catalog.pool(stage: .lunch, weekday: 3).isEmpty, "lunch has no lines")
    expect(catalog.pool(stage: .missedDayRest, weekday: 3).isEmpty, "rest has no lines")
    expect(catalog.pool(stage: .working, weekday: 3).count == 10, "early has ten lines")
    if let line = catalog.pick(stage: .working, weekday: 3, avoiding: nil) {
        expect(catalog.pool(stage: .working, weekday: 3).contains(line), "pick stays inside the stage")
    } else {
        expect(false, "working stage should pick a line")
    }
    expect(catalog.pick(stage: .lunch, weekday: 3, avoiding: nil) == nil, "lunch picks nothing")
}

private func checkMenuBarClock() {
    expect(ClockFormat.menuBarCountdown(now: clock("16:15"), off: clock("18:30")) == "02:15", "16:15 to 18:30 is 02:15")
    expect(ClockFormat.menuBarCountdown(now: clock("10:36"), off: clock("18:30")) == "07:54", "10:36 to 18:30 is 07:54")
    expect(ClockFormat.menuBarCountdown(now: clock("18:29:00"), off: clock("18:30")) == "00:01", "one full minute left")
    expect(ClockFormat.menuBarCountdown(now: clock("18:29:30"), off: clock("18:30")) == "00:00", "partial minute reads 00:00")
    expect(ClockFormat.menuBarCountdown(now: clock("18:30:00"), off: clock("18:30")) == "00:00", "at clock-out")
    expect(ClockFormat.menuBarCountdown(now: clock("19:10:00"), off: clock("18:30")) == "00:00", "after clock-out")
    expect(ClockFormat.menuBarCountdown(now: clock("09:00"), off: clock("17:45")) == "08:45", "uses the configured clock-out")
    let quota = clock("8:00")
    let monthly = 21750 * 100
    expect(ClockFormat.earnedCents(worked: 0, quota: quota, monthlyCents: monthly) == 0, "no work earns nothing")
    expect(ClockFormat.earnedCents(worked: 120, quota: quota, monthlyCents: 0) == 0, "no salary earns nothing")
    expect(ClockFormat.earnedCents(worked: 120, quota: quota, monthlyCents: monthly) == 417, "two minutes of a 1000-yuan day")
    expect(ClockFormat.earnedLine(worked: 120, quota: quota, monthlyCents: monthly) == "今日已赚 ¥4.17", "yuan with two decimals")
    expect(ClockFormat.earnedLine(worked: 120, quota: quota, monthlyCents: monthly, currency: .usd) == "今日已赚 $4.17", "dollars use $")
    expect(ClockFormat.earnedLine(worked: 120, quota: quota, monthlyCents: monthly, currency: .eur) == "今日已赚 €4.17", "euros use €")
    expect(ClockFormat.earnedLine(worked: 120, quota: quota, monthlyCents: monthly, currency: .gbp) == "今日已赚 £4.17", "pounds use £")
    expect(Currency.cny.unit == "元" && Currency.usd.unit == "$", "salary field unit follows the currency")
    expect(ClockFormat.earnedCents(worked: quota, quota: quota, monthlyCents: monthly) == 100000, "a full counted day is one daily salary")
    expect(ClockFormat.statusBarText(style: .untilOff, now: clock("16:15:10"), off: clock("18:30"), worked: 0, quota: quota, monthlyCents: 0) == "02:14:50", "menu bar countdown includes seconds")
    expect(ClockFormat.statusBarText(style: .untilOff, now: clock("18:30:01"), off: clock("18:30"), worked: 0, quota: quota, monthlyCents: 0) == "00:00:00", "menu bar is zero after clock-out")
    expect(ClockFormat.statusBarText(style: .worked, now: 0, off: clock("18:30"), worked: 125, quota: quota, monthlyCents: 0) == "00:02:05", "menu bar worked time")
    expect(ClockFormat.statusBarText(style: .worked, now: 0, off: clock("18:30"), worked: 0, quota: quota, monthlyCents: monthly) == "00:00:00", "not clocked in shows zero time")
    expect(ClockFormat.statusBarText(style: .earned, now: 0, off: clock("18:30"), worked: 120, quota: quota, monthlyCents: monthly) == "¥4.17", "menu bar money carries the currency symbol")
    expect(ClockFormat.statusBarText(style: .earned, now: 0, off: clock("18:30"), worked: 0, quota: quota, monthlyCents: monthly) == "¥0.00", "no work shows ¥0.00")
    expect(ClockFormat.statusBarText(style: .earned, now: 0, off: clock("18:30"), worked: 120, quota: quota, monthlyCents: monthly, currency: .usd) == "$4.17", "menu bar money follows the currency")
    // No punch: earnings auto-accrue from the 09:30 scheduled start.
    let auto = StageEngine.earnedWorkedSeconds(moment: moment(3, "11:30:00"), record: record(), schedule: standard)
    expect(auto == 7200, "earned auto-accrues without clock-in")
    let beforeStart = StageEngine.earnedWorkedSeconds(moment: moment(3, "09:00:00"), record: record(), schedule: standard)
    expect(beforeStart == 0, "no earnings before scheduled start")
    let afterOff = StageEngine.earnedWorkedSeconds(moment: moment(3, "20:00:00"), record: record(), schedule: standard)
    expect(afterOff == 28800, "auto earnings stop at clock-out time")
    // Clocked in but forgot to clock out: frozen at 18:30, sync with countdown.
    let frozen = StageEngine.earnedWorkedSeconds(moment: moment(3, "18:31:00"), record: record("12:08:00"), schedule: standard)
    let frozenLater = StageEngine.earnedWorkedSeconds(moment: moment(3, "20:00:00"), record: record("12:08:00"), schedule: standard)
    expect(frozen == frozenLater && frozen == 19800, "clocked-in earnings freeze at clock-out time")
    let overtime = StageEngine.earnedWorkedSeconds(moment: moment(3, "20:00:00"), record: record("12:08:00", overtime: true), schedule: standard)
    expect(overtime == 25200, "confirmed overtime keeps counting")
}

@main
enum RunCases {
    static func main() {
        checkNominal()
        checkMockup()
        checkMakeupAndSettings()
        checkCopy()
        checkMenuBarClock()

        if failures == 0 {
            print("ok")
        } else {
            fputs("\(failures) failed\n", stderr)
            exit(1)
        }
    }
}
