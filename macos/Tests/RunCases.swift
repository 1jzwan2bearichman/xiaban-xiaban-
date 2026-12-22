import Foundation

// Same cases as macos/Tests/test_engine.py. The build script runs this on a
// Mac before packaging. v3.3: countdown only, no clock-in/out; countdown
// and earnings share one progress and stop together at off time.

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

private var standard: Schedule {
    var s = Schedule.default
    s.monthlySalaryCents = 800000
    return s
}

private func show(_ weekday: Int, _ time: String, rules: Schedule = standard, restDay: Bool = false) -> Presentation {
    StageEngine.present(moment: moment(weekday, time), schedule: rules, restDay: restDay)
}

private func checkNominal() {
    expect(standard.nominalStart == clock("09:30"), "default start should be 09:30")
    expect(standard.isValid, "default schedule is valid")
    expect(WorkMath.nominalStart(off: clock("17:00"), work: clock("8:00"), lunchStart: Schedule.lunchStart, lunchEnd: Schedule.lunchEnd) == clock("08:00"), "17:00 / 8h starts at 08:00")
    expect(WorkMath.nominalStart(off: clock("19:00"), work: clock("8:00"), lunchStart: Schedule.lunchStart, lunchEnd: Schedule.lunchEnd) == clock("10:00"), "19:00 / 8h starts at 10:00")
    expect(WorkMath.nominalStart(off: clock("07:00"), work: clock("8:00"), lunchStart: Schedule.lunchStart, lunchEnd: Schedule.lunchEnd) == nil, "07:00 / 8h does not fit")
    expect(!Schedule(offHour: 7, offMinute: 0, workSeconds: 8 * 3600).isValid, "impossible schedule is rejected")
    let laterStart = Schedule.default.applying(start: clock("10:00"), off: clock("18:30"), work: 0, edited: .start)
    expect(laterStart?.workSeconds == clock("7:30"), "moving the start recomputes the quota")
    let longerDay = laterStart?.applying(start: clock("10:00"), off: 0, work: clock("8:00"), edited: .work)
    expect(longerDay?.offText == "19:00", "editing the quota moves off time")
    expect(Schedule.default.applying(start: clock("19:00"), off: clock("18:30"), work: 0, edited: .start) == nil, "start after off time is rejected")
    expect(WorkMath.offTime(start: clock("09:30"), work: clock("8:00"), lunchStart: Schedule.lunchStart, lunchEnd: Schedule.lunchEnd) == clock("18:30"), "default day ends at 18:30")
}

private func checkBoundaries() {
    let daily = 8000.0 / 21.75
    let before = show(3, "09:29:00")
    expect(before.stage == .beforeWork && before.hoursValue == "未开始" && before.offValue == "09:01:00", "09:29 before work")
    expect(before.earnedAmount == 0 && before.progress == 0 && before.pill == "09:30 上班", "09:29 nothing earned yet")

    let start = show(3, "09:30:00")
    expect(start.stage == .working && start.offValue == "09:00:00" && start.earnedAmount == 0, "09:30 both start")
    let hourIn = show(3, "10:30:00")
    expect(abs(hourIn.earnedAmount - daily / 8) < 0.001 && abs(hourIn.progress - 0.125) < 0.0001, "10:30 one eighth earned")

    let noon = show(3, "12:00:00")
    let lunch = show(3, "12:30:00")
    expect(noon.stage == .lunch && noon.workedLine == "今日已上 02:30", "12:00 lunch")
    expect(lunch.earnedAmount == noon.earnedAmount && lunch.offValue == "06:00:00", "lunch pauses money, countdown continues")

    let resume = show(3, "13:00:00")
    expect(resume.stage == .working && resume.workedLine == "今日已上 02:30" && resume.offValue == "05:30:00", "13:00 resumes")

    let bell = show(3, "18:30:00")
    expect(bell.stage == .celebrate && bell.offValue == "00:00:00" && bell.hoursValue == "已满 8 小时", "18:30 stop together")
    expect(abs(bell.earnedAmount - daily) < 0.001 && bell.progress == 1, "18:30 full daily pay")

    for time in ["18:31:00", "20:00:00", "23:59:00"] {
        let after = show(3, time)
        expect(after.stage == .overdue && after.offValue == "00:00:00", "\(time) countdown stays zero")
        expect(after.earnedAmount == bell.earnedAmount && after.workedLine == "今日已上 08:00", "\(time) earnings frozen")
        expect(after.pill == "18:30 已过 · 金额已停", "\(time) pill")
    }
    expect(show(3, "18:30:09").stage == .celebrate, "celebration lasts 10 seconds")
    expect(show(3, "18:30:10").stage == .overdue, "celebration ends at 10 seconds")

    // One progress behind both readouts at every boundary.
    for time in ["09:29:00", "09:30:00", "12:00:00", "13:00:00", "18:30:00", "18:31:00", "20:00:00"] {
        let view = show(3, time)
        expect(abs(view.earnedAmount - daily * view.progress) < 0.001, "\(time) earned = daily x progress")
    }
}

private func checkStages() {
    let last = show(3, "17:35:00")
    expect(last.stage == .lastHour && last.offValue == "00:55:00" && last.workedLine == "今日已上 07:05", "17:35 last hour")
    expect(show(3, "17:30:00").stage == .working, "exactly one hour is not last hour yet")
    let weekend = show(6, "11:00:00")
    expect(weekend.stage == .weekendSleep && weekend.weekendTitle == "周末快乐" && weekend.pill == "周末休息", "saturday")
    let rest = show(3, "10:00:00", restDay: true)
    expect(rest.stage == .weekendSleep && rest.isRestDay && rest.weekendTitle == "休息日快乐" && rest.pill == "今天休息", "marked rest day")
    expect(StageEngine.summary(rest, schedule: standard) == "今天休息", "rest summary")
    expect(WorkMath.wallClock(now: clock("11:50:00"), need: clock("0:30"), lunchStart: Schedule.lunchStart, lunchEnd: Schedule.lunchEnd) == clock("1:30"), "future lunch is waited out")
}

private func checkCopy() {
    let path = CommandLine.arguments.dropFirst().first ?? "copy/copy.json"
    guard let catalog = CopyCatalog.load(from: URL(fileURLWithPath: path)) else {
        expect(false, "could not load \(path)")
        return
    }
    expect(catalog.pool(stage: .working, weekday: 3).first == "还早呢，先把手上的活儿理一理。", "early copy")
    expect(catalog.pool(stage: .lastHour, weekday: 3).first == "最后一小时，眼睛已经开始往门口瞟了。", "last-hour copy")
    expect(catalog.pool(stage: .overdue, weekday: 3).first == "八小时满了，钟却还不放人。", "overdue copy")
    expect(catalog.pool(stage: .celebrate, weekday: 3).first == "18:30，下班！今天辛苦啦。", "celebration copy")
    expect(catalog.pool(stage: .weekendSleep, weekday: 6).first == "已下班，先躺为敬。", "rest copy")
    expect(!catalog.pool(stage: .beforeWork, weekday: 3).isEmpty, "before-work copy exists")
    expect(!catalog.pool(stage: .lunch, weekday: 3).isEmpty, "lunch copy exists")
    expect(catalog.pool(stage: .working, weekday: 1).contains("周一嘛，慢慢进入状态。"), "Monday egg")
    expect(catalog.pool(stage: .working, weekday: 5).contains("周五了，胜利就在今晚。"), "Friday egg")
}

private func checkMenuBar() {
    expect(ClockFormat.menuBarCountdown(now: clock("16:15"), off: clock("18:30")) == "02:15", "16:15 to 18:30 is 02:15")
    expect(ClockFormat.menuBarCountdown(now: clock("18:30"), off: clock("18:30")) == "00:00", "at off time")
    expect(ClockFormat.menuBarCountdown(now: clock("20:00"), off: clock("18:30")) == "00:00", "after off time")
    let quota = clock("8:00")
    let monthly = 21750 * 100
    expect(ClockFormat.earnedCents(worked: quota, quota: quota, monthlyCents: monthly) == 100000, "full day is one daily salary")
    expect(ClockFormat.earnedLine(worked: 120, quota: quota, monthlyCents: monthly) == "今日已赚 ¥4.17", "two decimals")
    expect(ClockFormat.statusBarText(style: .untilOff, now: clock("20:00"), off: clock("18:30"), worked: quota, quota: quota, monthlyCents: monthly) == "00:00:00", "menu countdown zero after off")
    expect(ClockFormat.statusBarText(style: .worked, now: 0, off: clock("18:30"), worked: quota, quota: quota, monthlyCents: monthly) == "08:00:00", "menu worked full day")
    expect(ClockFormat.statusBarText(style: .earned, now: 0, off: clock("18:30"), worked: quota, quota: quota, monthlyCents: 800000) == "¥367.82", "menu earned full day")
    expect(StageEngine.earnedWorkedSeconds(moment: moment(3, "09:00:00"), schedule: standard) == 0, "nothing before start")
    expect(StageEngine.earnedWorkedSeconds(moment: moment(3, "20:00:00"), schedule: standard) == 28800, "frozen at quota after off")
}

@main
enum RunCases {
    static func main() {
        checkNominal()
        checkBoundaries()
        checkStages()
        checkCopy()
        checkMenuBar()
        if failures == 0 {
            print("ok")
        } else {
            fputs("\(failures) failed\n", stderr)
            exit(1)
        }
    }
}
