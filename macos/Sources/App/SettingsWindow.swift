import AppKit

final class SettingsController: NSObject, NSTextFieldDelegate, NSWindowDelegate {
    private let session: Session
    private let window: NSWindow
    private let startHour = NSStepper()
    private let startMinute = NSStepper()
    private let offHour = NSStepper()
    private let offMinute = NSStepper()
    private let workHour = NSStepper()
    private let workMinute = NSStepper()
    private let startHourField = NSTextField()
    private let startMinuteField = NSTextField()
    private let offHourField = NSTextField()
    private let offMinuteField = NSTextField()
    private let workHourField = NSTextField()
    private let workMinuteField = NSTextField()
    private let salaryField = NSTextField()
    private let dailyLabel = NSTextField(labelWithString: "")
    private let currencyPopup = NSPopUpButton()
    private let stylePopup = NSPopUpButton()
    private let hintLabel = NSTextField(wrappingLabelWithString: "")
    private let errorLabel = NSTextField(labelWithString: "")
    private let loginBox = NSButton(checkboxWithTitle: "开机时启动", target: nil, action: nil)
    private let restBox = NSButton(checkboxWithTitle: "今天休息", target: nil, action: nil)
    private let copyBox = NSButton(checkboxWithTitle: "胶囊文案轮播", target: nil, action: nil)
    private let clockButton = NSButton(title: "打上班卡", target: nil, action: nil)
    private let undoButton = NSButton(title: "撤销打卡", target: nil, action: nil)
    private let dayStatusLabel = NSTextField(wrappingLabelWithString: "")
    private var refreshTimer: Timer?

    init(session: Session) {
        self.session = session
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 430),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        super.init()
        window.title = "设置"
        // Match the black capsule: dark appearance throughout.
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(hex: 0x1C1C1E)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(NSSize(width: 520, height: 716))
        build()
        // Login-item status is read only when the window opens, never at launch.
    }

    func show() {
        reloadFields()
        startRefreshTimer()
        window.center()
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        window.makeKeyAndOrderFront(nil)
    }

    private func build() {
        let content = NSView()
        window.contentView = content

        configure(stepper: startHour, min: 0, max: 23)
        configure(stepper: startMinute, min: 0, max: 59)
        configure(stepper: offHour, min: 0, max: 23)
        configure(stepper: offMinute, min: 0, max: 59)
        configure(stepper: workHour, min: 0, max: 16)
        configure(stepper: workMinute, min: 0, max: 59)
        configure(field: startHourField)
        configure(field: startMinuteField)
        configure(field: offHourField)
        configure(field: offMinuteField)
        configure(field: workHourField)
        configure(field: workMinuteField)

        let startRow = row(
            title: "上班时间",
            controls: [startHourField, label("时"), startHour, startMinuteField, label("分"), startMinute]
        )
        let offRow = row(
            title: "下班时间",
            controls: [offHourField, label("时"), offHour, offMinuteField, label("分"), offMinute]
        )
        let workRow = row(
            title: "每天工作时长",
            controls: [workHourField, label("小时"), workHour, workMinuteField, label("分"), workMinute]
        )
        salaryField.placeholderString = "不填为 0"
        salaryField.alignment = .right
        salaryField.font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        salaryField.target = self
        salaryField.delegate = self
        salaryField.action = #selector(valuesChanged(_:))
        salaryField.translatesAutoresizingMaskIntoConstraints = false
        salaryField.widthAnchor.constraint(equalToConstant: 120).isActive = true
        currencyPopup.addItems(withTitles: Currency.allCases.map(\.menuTitle))
        currencyPopup.target = self
        currencyPopup.action = #selector(currencyChanged)
        let salaryRow = row(title: "月薪", controls: [salaryField, currencyPopup])
        dailyLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        stylePopup.addItems(withTitles: ["距离下班多久", "已上班多久", "今日已赚多少"])
        stylePopup.target = self
        stylePopup.action = #selector(styleChanged)
        let styleRow = row(title: "状态栏样式", controls: [stylePopup])

        // Today's clock + rest controls live here too, not only in the
        // menu-bar menu where they were hard to find. Both read and write
        // the same Session state as the menu items, so the two surfaces
        // can never disagree.
        clockButton.bezelStyle = .rounded
        clockButton.target = self
        clockButton.action = #selector(clockTapped)
        undoButton.bezelStyle = .rounded
        undoButton.target = self
        undoButton.action = #selector(undoTapped)
        undoButton.isHidden = true
        restBox.target = self
        restBox.action = #selector(restToggled)
        let dayRow = row(title: "今日", controls: [clockButton, undoButton, restBox])
        copyBox.target = self
        copyBox.action = #selector(copyToggled)
        let copyRow = row(title: "胶囊", controls: [copyBox])
        dayStatusLabel.font = NSFont.systemFont(ofSize: 12)
        dayStatusLabel.textColor = .secondaryLabelColor
        dayStatusLabel.maximumNumberOfLines = 0
        dayStatusLabel.preferredMaxLayoutWidth = 460

        hintLabel.font = NSFont.systemFont(ofSize: 12)
        hintLabel.textColor = .secondaryLabelColor
        hintLabel.maximumNumberOfLines = 0
        hintLabel.preferredMaxLayoutWidth = 460
        hintLabel.stringValue = "今日已赚不用打卡也会从上班时间自动累计，精确到分实时跳动；打卡后按实际时间算；到下班时间金额自动停，真加班在菜单栏点「确认加班」才继续涨。改上班时间或下班时间，工作时长会按两端之间、扣掉午休 12:00–13:00 之后重算。改工作时长，下班时间跟着移，上班时间不动。三个数始终对得上。默认上班 09:30、下班 18:30、每天 8 小时。工作日是周一到周五。"
        errorLabel.font = NSFont.systemFont(ofSize: 12)
        errorLabel.textColor = .systemRed
        errorLabel.maximumNumberOfLines = 2
        errorLabel.stringValue = ""

        loginBox.target = self
        loginBox.action = #selector(loginToggled)
        let loginHint = NSTextField(wrappingLabelWithString: "默认关闭。勾选后才会注册登录项；系统如果还要你确认，到「系统设置 → 通用 → 登录项」里允许即可。移动应用之后需要重新勾选。")
        loginHint.font = NSFont.systemFont(ofSize: 12)
        loginHint.textColor = .secondaryLabelColor
        loginHint.maximumNumberOfLines = 0
        loginHint.preferredMaxLayoutWidth = 420

        let footnote = NSTextField(wrappingLabelWithString: "打卡可以点桌面胶囊、用上面的按钮，或从菜单栏菜单里打；「今天休息」开关和菜单栏里的是同一个。过了晚上 12 点还没打下班卡，会自动结束当天，第二天重新开始，隔夜不计入。这个应用不联网，也不申请辅助功能或屏幕录制权限。")
        footnote.font = NSFont.systemFont(ofSize: 12)
        footnote.textColor = .secondaryLabelColor
        footnote.maximumNumberOfLines = 0
        footnote.preferredMaxLayoutWidth = 420

        let header = NSTextField(labelWithString: "下班倒计时")
        header.font = NSFont.systemFont(ofSize: 20, weight: .semibold)
        let subheader = NSTextField(labelWithString: "动态岛胶囊 · 大数字 · 今日已赚实时跳动")
        subheader.font = NSFont.systemFont(ofSize: 12)
        subheader.textColor = .secondaryLabelColor
        let done = NSButton(title: "完成", target: self, action: #selector(close))
        done.bezelStyle = .rounded
        done.keyEquivalent = "\r"

        let stack = NSStackView(views: [
            header, subheader, startRow, offRow, workRow, salaryRow, dailyLabel, styleRow, dayRow, copyRow, dayStatusLabel, hintLabel, errorLabel, loginBox, loginHint, footnote, done,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            dayStatusLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            hintLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
            loginHint.widthAnchor.constraint(equalTo: stack.widthAnchor),
            footnote.widthAnchor.constraint(equalTo: stack.widthAnchor),
            errorLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    private func configure(stepper: NSStepper, min: Double, max: Double) {
        stepper.minValue = min
        stepper.maxValue = max
        stepper.increment = 1
        stepper.valueWraps = false
        stepper.target = self
        stepper.action = #selector(valuesChanged(_:))
    }

    private func configure(field: NSTextField) {
        field.alignment = .right
        field.font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        field.target = self
        field.delegate = self
        field.action = #selector(valuesChanged(_:))
        field.placeholderString = "0"
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: 48).isActive = true
    }

    private func label(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = NSFont.systemFont(ofSize: 13)
        return field
    }

    private func row(title: String, controls: [NSView]) -> NSView {
        let titleField = NSTextField(labelWithString: title)
        titleField.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        titleField.translatesAutoresizingMaskIntoConstraints = false
        titleField.widthAnchor.constraint(equalToConstant: 96).isActive = true
        let controlsStack = NSStackView(views: controls)
        controlsStack.orientation = .horizontal
        controlsStack.spacing = 6
        let row = NSStackView(views: [titleField, controlsStack])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        return row
    }

    private func reloadFields() {
        errorLabel.stringValue = ""
        let schedule = session.schedule
        let start = schedule.nominalStart ?? (9 * 3600 + 30 * 60)
        startHour.integerValue = start / 3600
        startMinute.integerValue = (start % 3600) / 60
        offHour.integerValue = schedule.offHour
        offMinute.integerValue = schedule.offMinute
        workHour.integerValue = schedule.workSeconds / 3600
        workMinute.integerValue = (schedule.workSeconds % 3600) / 60
        syncFieldsFromSteppers()
        salaryField.stringValue = salaryText(schedule.monthlySalaryCents)
        if let index = Currency.allCases.firstIndex(of: schedule.currency) {
            currencyPopup.selectItem(at: index)
        }
        switch schedule.statusBarStyle {
        case .worked: stylePopup.selectItem(at: 1)
        case .earned: stylePopup.selectItem(at: 2)
        case .untilOff: stylePopup.selectItem(at: 0)
        }
        // Registered but awaiting system approval still counts as "on";
        // showing it off invites a second register() that can throw.
        loginBox.state = (LoginItem.isEnabled || LoginItem.needsSystemApproval) ? .on : .off
        refreshDayControls()
        refreshPay(schedule)
        if LoginItem.needsSystemApproval {
            errorLabel.stringValue = "开机启动还在等系统允许。请到「系统设置 → 通用 → 登录项」里打开「下班倒计时」。"
        }
    }

    private func syncFieldsFromSteppers() {
        startHourField.stringValue = "\(startHour.integerValue)"
        startMinuteField.stringValue = "\(startMinute.integerValue)"
        offHourField.stringValue = "\(offHour.integerValue)"
        offMinuteField.stringValue = String(format: "%02d", offMinute.integerValue)
        workHourField.stringValue = "\(workHour.integerValue)"
        workMinuteField.stringValue = "\(workMinute.integerValue)"
    }

    /// Salary applies as you type, so the menu-bar amount starts moving
    /// immediately instead of waiting for focus loss / Return.
    func controlTextDidChange(_ obj: Notification) {
        if obj.object as AnyObject? === salaryField,
           salaryCents(from: salaryField.stringValue) != nil {
            commitSalary()
        }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        applyFieldsToSteppers()
        if obj.object as AnyObject? === salaryField {
            commitSalary()
        } else if let edited = clockEdit(for: obj.object) {
            commitClocks(edited)
        }
    }

    /// Steppers already hold the new value. Text fields are read only when the user typed in one,
    /// otherwise a stepper click would be overwritten by the field's previous text.
    @objc private func valuesChanged(_ sender: Any?) {
        if sender is NSTextField {
            applyFieldsToSteppers()
        }
        if sender as AnyObject? === salaryField {
            commitSalary()
        } else if let edited = clockEdit(for: sender) {
            commitClocks(edited)
        }
    }

    private func clockEdit(for sender: Any?) -> ScheduleEdit? {
        let object = sender as AnyObject?
        let start: [NSControl] = [startHour, startMinute, startHourField, startMinuteField]
        let off: [NSControl] = [offHour, offMinute, offHourField, offMinuteField]
        let work: [NSControl] = [workHour, workMinute, workHourField, workMinuteField]
        if start.contains(where: { $0 === object }) { return .start }
        if off.contains(where: { $0 === object }) { return .off }
        if work.contains(where: { $0 === object }) { return .work }
        return nil
    }

    private func commitClocks(_ edited: ScheduleEdit) {
        let start = startHour.integerValue * 3600 + startMinute.integerValue * 60
        let off = offHour.integerValue * 3600 + offMinute.integerValue * 60
        let work = workHour.integerValue * 3600 + workMinute.integerValue * 60
        if let next = session.schedule.applying(start: start, off: off, work: work, edited: edited) {
            errorLabel.stringValue = ""
            session.updateSchedule(next)
            applyClockControls(next)
            refreshPay(next)
        } else {
            errorLabel.stringValue = clockError(start: start, off: off, work: work, edited: edited)
        }
        syncFieldsFromSteppers()
    }

    private func commitSalary() {
        guard let parsed = salaryCents(from: salaryField.stringValue) else {
            errorLabel.stringValue = "月薪请填一个不小于 0 的数字。不填就是 0。"
            return
        }
        var schedule = session.schedule
        schedule.monthlySalaryCents = parsed
        errorLabel.stringValue = ""
        session.updateSchedule(schedule)
        refreshPay(schedule)
    }

    private func applyClockControls(_ schedule: Schedule) {
        let start = schedule.nominalStart ?? (9 * 3600 + 30 * 60)
        startHour.integerValue = start / 3600
        startMinute.integerValue = (start % 3600) / 60
        offHour.integerValue = schedule.offHour
        offMinute.integerValue = schedule.offMinute
        workHour.integerValue = schedule.workSeconds / 3600
        workMinute.integerValue = (schedule.workSeconds % 3600) / 60
    }

    private func clockError(start: Int, off: Int, work: Int, edited: ScheduleEdit) -> String {
        switch edited {
        case .work:
            if work < Schedule.minimumWork { return "每天工作时长至少 30 分钟。" }
            if work > Schedule.maximumWork { return "每天工作时长最多 16 小时。" }
            return "这样算下来下班时间会超过当天。把工作时长缩短，或把上班时间调早。"
        case .start, .off:
            if start >= off { return "上班时间要早于下班时间。" }
            let counted = WorkMath.worked(
                from: start, to: off, lunchStart: Schedule.lunchStart, lunchEnd: Schedule.lunchEnd
            )
            if counted < Schedule.minimumWork { return "扣掉午休后，每天工作时长至少 30 分钟。" }
            if counted > Schedule.maximumWork { return "扣掉午休后，每天工作时长最多 16 小时。" }
            return "这个上下班时间不成立。"
        }
    }

    private func applyFieldsToSteppers() {
        if let value = Int(startHourField.stringValue) { startHour.integerValue = value }
        if let value = Int(startMinuteField.stringValue) { startMinute.integerValue = value }
        if let value = Int(offHourField.stringValue) { offHour.integerValue = value }
        if let value = Int(offMinuteField.stringValue) { offMinute.integerValue = value }
        if let value = Int(workHourField.stringValue) { workHour.integerValue = value }
        if let value = Int(workMinuteField.stringValue) { workMinute.integerValue = value }
    }

    private func refreshPay(_ schedule: Schedule) {
        let daily = ClockFormat.earnedCents(
            worked: schedule.workSeconds,
            quota: schedule.workSeconds,
            monthlyCents: schedule.monthlySalaryCents
        )
        dailyLabel.stringValue = "日薪 \(schedule.currency.symbol)\(ClockFormat.yuanText(daily))（月薪 ÷ 21.75）"
    }

    private func selectedCurrency() -> Currency {
        let index = currencyPopup.indexOfSelectedItem
        guard Currency.allCases.indices.contains(index) else { return .cny }
        return Currency.allCases[index]
    }

    private func salaryCents(from text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "¥", with: "")
            .replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: "€", with: "")
            .replacingOccurrences(of: "£", with: "")
            .replacingOccurrences(of: "元", with: "")
        if trimmed.isEmpty { return 0 }
        guard let yuan = Double(trimmed), yuan >= 0, yuan <= 10_000_000 else { return nil }
        return Int((yuan * 100).rounded())
    }

    private func salaryText(_ cents: Int) -> String {
        if cents <= 0 { return "" }
        if cents % 100 == 0 { return "\(cents / 100)" }
        return ClockFormat.yuanText(cents)
    }

    @objc private func currencyChanged() {
        var schedule = session.schedule
        let currency = selectedCurrency()
        guard schedule.currency != currency else { return }
        schedule.currency = currency
        session.updateSchedule(schedule)
        refreshPay(schedule)
    }

    @objc private func styleChanged() {
        let style: StatusBarStyle
        switch stylePopup.indexOfSelectedItem {
        case 1: style = .worked
        case 2: style = .earned
        default: style = .untilOff
        }
        var schedule = session.schedule
        guard schedule.statusBarStyle != style else { return }
        schedule.statusBarStyle = style
        session.updateSchedule(schedule)
    }

    @objc private func loginToggled() {
        let want = loginBox.state == .on
        do {
            try LoginItem.setEnabled(want)
            if want && LoginItem.needsSystemApproval {
                errorLabel.stringValue = "开机启动还在等系统允许。请到「系统设置 → 通用 → 登录项」里打开「下班倒计时」。"
            } else if !want {
                errorLabel.stringValue = ""
            } else {
                errorLabel.stringValue = ""
            }
        } catch {
            loginBox.state = LoginItem.isEnabled ? .on : .off
            errorLabel.stringValue = "开机启动没能改成功。把应用留在现在的位置再试一次；不需要关闭 Gatekeeper，也不用开辅助功能。"
        }
    }

    // MARK: - Today: clock + rest (shared Session state with the menu)

    /// While the window is open, re-read Session state a few times a second
    /// so clock/rest changes made from the menu bar or the capsule, stage
    /// progression, and the 15s undo window expiry all show up here
    /// instead of leaving stale controls.
    private func startRefreshTimer() {
        refreshTimer?.invalidate()
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self, self.window.isVisible else { return }
            self.refreshDayControls()
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    private func refreshDayControls(now: Date = Date()) {
        let moment = Moment(date: now)
        let isWorkday = session.schedule.isWorkday(moment.weekday)
        let isRest = session.isRestDay(moment)
        restBox.state = isRest ? .on : .off
        copyBox.state = session.schedule.copyRotation ? .on : .off
        // Same rule as the menu item: on a weekend today is already rest.
        restBox.isEnabled = isWorkday
        switch session.menuClockAction(now: now) {
        case .clockIn:
            clockButton.title = "打上班卡"
            clockButton.isEnabled = true
            dayStatusLabel.stringValue = "还没打上班卡。不打卡今日已赚也会从上班时间自动累计，打卡后按实际时间算。"
        case .makeup:
            clockButton.title = "补上班卡"
            clockButton.isEnabled = true
            dayStatusLabel.stringValue = "已过上班时间还没打卡，可以补一张上班卡。"
        case .clockOut:
            clockButton.title = "打下班卡"
            clockButton.isEnabled = true
            dayStatusLabel.stringValue = "工作中。打下班卡后今日已赚冻结在下班时刻。"
        case .none:
            clockButton.isEnabled = false
            if isRest {
                clockButton.title = "打上班卡"
                dayStatusLabel.stringValue = "今天休息中，不打卡。关掉「今天休息」就恢复上班日。"
            } else if !isWorkday {
                clockButton.title = "打上班卡"
                dayStatusLabel.stringValue = "周末休息，不用打卡。"
            } else {
                clockButton.title = "已打下班卡"
                dayStatusLabel.stringValue = "今天已打下班卡。打错了可以在 15 秒内撤销。"
            }
        }
        undoButton.isHidden = !session.canUndoTap(now: now)
    }

    @objc private func clockTapped() {
        // Same path as the menu-bar clock item: named action, no undo-toggle.
        session.tap(now: Date(), allowUndo: false)
        refreshDayControls()
    }

    @objc private func undoTapped() {
        session.undoLastTap(now: Date())
        refreshDayControls()
    }

    @objc private func copyToggled() {
        var schedule = session.schedule
        schedule.copyRotation = copyBox.state == .on
        session.updateSchedule(schedule)
        refreshDayControls()
    }

    @objc private func restToggled() {
        session.toggleRestToday(now: Date())
        refreshDayControls()
    }

    @objc private func close() {
        // Flush any half-typed field (e.g. salary) through end-editing first,
        // so closing the window cannot silently drop it.
        window.makeFirstResponder(nil)
        refreshTimer?.invalidate()
        refreshTimer = nil
        window.orderOut(nil)
    }

    func windowWillClose(_ notification: Notification) {
        window.makeFirstResponder(nil)
        refreshTimer?.invalidate()
        refreshTimer = nil
    }
}
