import AppKit

final class SettingsController: NSObject, NSTextFieldDelegate {
    private let session: Session
    private let window: NSWindow
    private let offHour = NSStepper()
    private let offMinute = NSStepper()
    private let workHour = NSStepper()
    private let workMinute = NSStepper()
    private let offHourField = NSTextField()
    private let offMinuteField = NSTextField()
    private let workHourField = NSTextField()
    private let workMinuteField = NSTextField()
    private let salaryField = NSTextField()
    private let salaryUnitLabel = NSTextField(labelWithString: "元")
    private let dailyLabel = NSTextField(labelWithString: "")
    private let currencyPopup = NSPopUpButton()
    private let stylePopup = NSPopUpButton()
    private let startLabel = NSTextField(labelWithString: "")
    private let hintLabel = NSTextField(wrappingLabelWithString: "")
    private let errorLabel = NSTextField(labelWithString: "")
    private let loginBox = NSButton(checkboxWithTitle: "开机时启动", target: nil, action: nil)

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
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 520, height: 600))
        build()
        // Login-item status is read only when the window opens, never at launch.
    }

    func show() {
        reloadFields()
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

        configure(stepper: offHour, min: 0, max: 23)
        configure(stepper: offMinute, min: 0, max: 59)
        configure(stepper: workHour, min: 0, max: 16)
        configure(stepper: workMinute, min: 0, max: 59)
        configure(field: offHourField)
        configure(field: offMinuteField)
        configure(field: workHourField)
        configure(field: workMinuteField)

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
        salaryUnitLabel.font = NSFont.systemFont(ofSize: 13)
        let salaryRow = row(title: "月薪", controls: [salaryField, salaryUnitLabel])
        currencyPopup.addItems(withTitles: Currency.allCases.map(\.menuTitle))
        currencyPopup.target = self
        currencyPopup.action = #selector(currencyChanged)
        let currencyRow = row(title: "币种", controls: [currencyPopup])
        dailyLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        stylePopup.addItems(withTitles: ["距离下班多久", "已上班多久", "今日已赚多少"])
        stylePopup.target = self
        stylePopup.action = #selector(styleChanged)
        let styleRow = row(title: "状态栏样式", controls: [stylePopup])

        startLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        hintLabel.font = NSFont.systemFont(ofSize: 12)
        hintLabel.textColor = .secondaryLabelColor
        hintLabel.maximumNumberOfLines = 0
        hintLabel.preferredMaxLayoutWidth = 420
        hintLabel.stringValue = "上班起点由下班时间往前推工作时长，并扣掉落在这段里的午休 12:00–13:00。默认 18:30、8 小时时，上班起点是 09:30。工作日是周一到周五。"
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

        let footnote = NSTextField(wrappingLabelWithString: "点团子打上班卡，再点打下班卡。过了晚上 12 点还没打下班卡，会自动结束当天，第二天重新开始，隔夜不计入。这个应用不联网，也不申请辅助功能或屏幕录制权限。")
        footnote.font = NSFont.systemFont(ofSize: 12)
        footnote.textColor = .secondaryLabelColor
        footnote.maximumNumberOfLines = 0
        footnote.preferredMaxLayoutWidth = 420

        let done = NSButton(title: "完成", target: self, action: #selector(close))
        done.bezelStyle = .rounded
        done.keyEquivalent = "\r"

        let stack = NSStackView(views: [
            offRow, workRow, currencyRow, salaryRow, dailyLabel, styleRow, startLabel, hintLabel, errorLabel, loginBox, loginHint, footnote, done,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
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
        let schedule = session.schedule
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
        loginBox.state = LoginItem.isEnabled ? .on : .off
        refreshStartLabel(schedule)
        if LoginItem.needsSystemApproval {
            errorLabel.stringValue = "开机启动还在等系统允许。请到「系统设置 → 通用 → 登录项」里打开「下班倒计时」。"
        }
    }

    private func syncFieldsFromSteppers() {
        offHourField.stringValue = "\(offHour.integerValue)"
        offMinuteField.stringValue = String(format: "%02d", offMinute.integerValue)
        workHourField.stringValue = "\(workHour.integerValue)"
        workMinuteField.stringValue = "\(workMinute.integerValue)"
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        applyFieldsToSteppers()
        commitSchedule()
    }

    /// Steppers already hold the new value. Text fields are read only when the user typed in one,
    /// otherwise a stepper click would be overwritten by the field's previous text.
    @objc private func valuesChanged(_ sender: Any?) {
        if sender is NSTextField {
            applyFieldsToSteppers()
        }
        commitSchedule()
    }

    private func commitSchedule() {
        let workSeconds = workHour.integerValue * 3600 + workMinute.integerValue * 60
        let parsedSalary = salaryCents(from: salaryField.stringValue)
        let salary = parsedSalary ?? session.schedule.monthlySalaryCents
        let candidate = Schedule(
            offHour: offHour.integerValue,
            offMinute: offMinute.integerValue,
            workSeconds: workSeconds,
            monthlySalaryCents: salary,
            currency: selectedCurrency(),
            statusBarStyle: session.schedule.statusBarStyle
        )
        if candidate.isValid {
            errorLabel.stringValue = parsedSalary == nil ? "月薪请填一个不小于 0 的数字。不填就是 0。" : ""
            session.updateSchedule(candidate)
            refreshStartLabel(candidate)
        } else if workSeconds < Schedule.minimumWork {
            errorLabel.stringValue = "每天工作时长至少 30 分钟。"
        } else {
            errorLabel.stringValue = "这样算下来上班起点会落到 0 点以前。把工作时长缩短，或把下班时间调晚。"
        }
        syncFieldsFromSteppers()
    }

    private func applyFieldsToSteppers() {
        if let value = Int(offHourField.stringValue) { offHour.integerValue = value }
        if let value = Int(offMinuteField.stringValue) { offMinute.integerValue = value }
        if let value = Int(workHourField.stringValue) { workHour.integerValue = value }
        if let value = Int(workMinuteField.stringValue) { workMinute.integerValue = value }
    }

    private func refreshStartLabel(_ schedule: Schedule) {
        if let start = schedule.nominalStart {
            startLabel.stringValue = "上班起点  \(ClockFormat.hm(start))"
            startLabel.textColor = .labelColor
        } else {
            startLabel.stringValue = "上班起点  —"
            startLabel.textColor = .systemRed
        }
        let daily = ClockFormat.earnedCents(
            worked: schedule.workSeconds,
            quota: schedule.workSeconds,
            monthlyCents: schedule.monthlySalaryCents
        )
        salaryUnitLabel.stringValue = schedule.currency.unit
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
        refreshStartLabel(schedule)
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

    @objc private func close() {
        window.orderOut(nil)
    }
}
