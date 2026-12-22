import AppKit

/// A single local wall-clock time, independent of the calendar range picker.
final class AgendaTimePicker: FlippedView {
    static let size = CGSize(width: 220, height: 156)
    var onChoose: ((Date?) -> Void)?
    private let theme: AppTheme
    private var minutes: Int
    private var invalid = false
    private let day: Date

    init(date: Date?, theme: AppTheme) {
        self.theme = theme
        let now = Date()
        let cal = Calendar.current
        day = cal.startOfDay(for: now)
        let initial = date.flatMap { $0 > now && cal.isDateInToday($0) ? $0 : nil } ?? now.addingTimeInterval(900)
        minutes = cal.isDateInToday(initial) ? cal.component(.hour, from: initial) * 60 + cal.component(.minute, from: initial) : 1439
        super.init(frame: CGRect(origin: .zero, size: Self.size))
        for (i, step) in [-60, 60, -1, 1].enumerated() {
            let x = [11, 78, 119, 186][i]
            let button = makeButton(step > 0 ? "+" : "−", x: CGFloat(x), y: 40, width: 23)
            button.setAccessibilityLabel([tr("减少一小时", "Decrease hour"), tr("增加一小时", "Increase hour"), tr("减少一分钟", "Decrease minute"), tr("增加一分钟", "Increase minute")][i])
            button.onClick = { [weak self] in
                guard let self else { return }
                if abs(step) == 60 {
                    self.minutes = (self.minutes + step + 1440) % 1440
                } else {
                    self.minutes = self.minutes / 60 * 60 + (self.minutes % 60 + step + 60) % 60
                }
                self.invalid = false
                self.needsDisplay = true
            }
        }
        for (i, step) in [15, 30, 60].enumerated() {
            let button = makeButton([tr("+15 分", "+15 min"), tr("+30 分", "+30 min"), tr("+1 小时", "+1 hr")][i], x: 11 + CGFloat(i) * 68, y: 76, width: 62)
            button.onClick = { [weak self] in
                let target = Date().addingTimeInterval(Double(step) * 60)
                self?.onChoose?(Calendar.current.dateInterval(of: .minute, for: target)?.start ?? target)
            }
        }
        makeButton(tr("清除时间", "Clear time"), x: 11, y: 117, width: 82).onClick = { [weak self] in self?.onChoose?(nil) }
        makeButton(tr("确定", "Done"), x: 101, y: 117, width: 108, primary: true).onClick = { [weak self] in
            guard let self else { return }
            let cal = Calendar.current
            guard let date = cal.date(bySettingHour: self.minutes / 60, minute: self.minutes % 60, second: 0,
                                      of: self.day, matchingPolicy: .strict),
                  cal.isDateInToday(date), date > Date() else {
                self.invalid = true
                self.needsDisplay = true
                return
            }
            self.onChoose?(date)
        }
    }

    required init?(coder: NSCoder) { nil }

    private func makeButton(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat, primary: Bool = false) -> StyledPillButton {
        let button = StyledPillButton(frame: CGRect(x: x, y: y, width: width, height: 25))
        button.titleText = text
        button.style(theme, primary: primary)
        addSubview(button)
        return button
    }

    override func draw(_ dirtyRect: NSRect) {
        let p = theme.palette
        if p.isDark { p.canvasBG.setFill(); bounds.fill() } else { PaperAppearance.draw(in: bounds) }
        p.border.setStroke()
        let frame = NSBezierPath(rect: bounds.insetBy(dx: 1, dy: 1))
        frame.lineWidth = 2
        frame.stroke()
        drawPanelLabel(invalid ? tr("请选择今天尚未到达的时间", "Choose a later time today") : tr("今天 · 计划完成时间", "Today · Task due time"),
              in: CGRect(x: 12, y: 11, width: 198, height: 18), color: invalid ? p.dangerText : p.primaryText, weight: .bold)
        for (x, text) in [(34, String(format: "%02d", minutes / 60)), (143, String(format: "%02d", minutes % 60))] {
            drawPanelLabel(text, in: CGRect(x: x, y: 38, width: 43, height: 27), color: p.primaryText, size: 21, weight: .bold, center: true)
        }
        drawPanelLabel(":", in: CGRect(x: 102, y: 39, width: 16, height: 26), color: p.primaryText, size: 18, weight: .bold, center: true)
    }
}

enum AgendaAction {
    case confirm, skip, postpone(Int), customize, cancel
}

/// The room stays light in both themes, just like its existing water and exercise bubbles.
final class AgendaBubble: FlippedView {
    var onAction: ((AgendaAction) -> Void)?
    private(set) var alert: AgendaAlert?
    private var position = ""
    private var rescheduling = false
    private var actions: [StyledPillButton] = []
    static let size = CGSize(width: 264, height: 72)

    func present(_ item: AgendaAlert, position: String) {
        if alert?.id != item.id { rescheduling = false }
        let changed = item != alert
        alert = item
        self.position = position
        toolTip = item.message
        if changed { rebuild() }
        needsDisplay = true
    }

    func clear() {
        alert = nil
        rescheduling = false
        isHidden = true
    }

    private func rebuild() {
        guard let alert else { return }
        actions.forEach { $0.removeFromSuperview() }
        actions.removeAll()
        func add(_ text: String, x: CGFloat, width: CGFloat, primary: Bool = false, handler: @escaping () -> Void) {
            let button = StyledPillButton(frame: CGRect(x: x, y: 33, width: width, height: 22))
            button.titleText = text
            button.style(.cozyRoom, primary: primary, size: 10)
            button.onClick = handler
            addSubview(button)
            actions.append(button)
        }
        if rescheduling {
            for (i, step) in [15, 30, 60].enumerated() {
                add([tr("+15分", "+15 min"), tr("+30分", "+30 min"), tr("+1小时", "+1 hr")][i], x: 8 + CGFloat(i) * 46, width: 42) { [weak self] in
                    self?.onAction?(.postpone(step))
                }
            }
            add(tr("自定义", "Custom"), x: 146, width: 45) { [weak self] in self?.onAction?(.customize) }
            add(tr("取消提醒", "Clear alert"), x: 195, width: 58) { [weak self] in self?.onAction?(.cancel) }
        } else if alert.todoID != nil {
            add("✓", x: 178, width: 36, primary: true) { [weak self] in self?.onAction?(.confirm) }
            actions.last?.setAccessibilityLabel(tr("完成待办", "Complete task"))
            add("✕", x: 219, width: 34) { [weak self] in
                self?.rescheduling = true
                self?.rebuild()
            }
            actions.last?.setAccessibilityLabel(tr("调整或取消提醒", "Edit or clear the alert"))
        } else {
            if alert.canSkip {
                add(tr("跳过后续", "Skip next alerts"), x: 130, width: 61) { [weak self] in self?.onAction?(.skip) }
            }
            add(tr("知道了 ✓", "Got it ✓"), x: 195, width: 58, primary: true) { [weak self] in self?.onAction?(.confirm) }
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let alert else { return }
        let p = AppTheme.cozyRoom.palette
        let box = NSBezierPath(roundedRect: CGRect(x: 1, y: 1, width: 259, height: 60), xRadius: 7, yRadius: 7)
        p.border.setFill()
        NSBezierPath(roundedRect: CGRect(x: 3, y: 3, width: 259, height: 60), xRadius: 7, yRadius: 7).fill()
        p.cardBG.setFill()
        box.fill()
        p.border.setStroke()
        box.lineWidth = 1.8
        box.stroke()
        let tail = NSBezierPath()
        tail.move(to: CGPoint(x: 236, y: 61))
        tail.line(to: CGPoint(x: 262, y: 71))
        tail.line(to: CGPoint(x: 248, y: 61))
        tail.fill()
        tail.lineWidth = 1.8
        tail.lineJoinStyle = .round
        tail.stroke()
        let text = rescheduling ? tr("稍后再问「\(alert.title)」", "Remind me about “\(alert.title)” later") : alert.message
        drawPanelLabel(text, in: CGRect(x: 11, y: 9, width: position.isEmpty ? 239 : 199, height: 19),
              color: p.primaryText, size: 12, weight: .bold)
        if !position.isEmpty {
            p.focusAccentSoft.setFill()
            CGRect(x: 213, y: 8, width: 40, height: 17).fill()
            drawPanelLabel(position, in: CGRect(x: 213, y: 10, width: 40, height: 15),
                  color: p.primaryText, size: 10, weight: .bold, center: true)
        }
        if !rescheduling {
            let width = (actions.first?.frame.minX ?? 254) - 15
            if alert.lead > 0 {
                drawPanelLabel(alert.detail, in: CGRect(x: 11, y: 29, width: width, height: 14),
                      color: p.primaryText, size: 10, weight: .semibold)
                drawPanelLabel(tr("提前", "Before") + AgendaPreferences.interval(alert.lead),
                      in: CGRect(x: 11, y: 43, width: width, height: 14), color: p.secondaryText, size: 9)
            } else {
                drawPanelLabel(alert.detail, in: CGRect(x: 11, y: 37, width: width, height: 16), color: p.secondaryText, size: 10)
            }
        }
    }
}

/// Calendar & Reminders tab inside Settings: unified default write calendar, reminder stages, and monitored calendars.
final class AgendaSettingsView: FlippedView {
    var onChange: ((AgendaPreferences) -> Void)?
    var onRequestAccess: (() -> Void)?
    var onSelectDefaultCalendar: (() -> Void)?

    private var preferences = AgendaPreferences()
    private var theme: AppTheme = .darkNotch
    private var calendars: [WritableCalendarOption] = []
    private var selectedCalendar: WritableCalendarOption?
    private var calendarCount = 0
    private var auth: CalendarAuthState = .notDetermined
    private var editing: Int?
    private var draft = 0
    private let defaultCalendarButton = StyledPillButton()
    private let permission = StyledPillButton()
    private let list = NSScrollView()
    private let document = FlippedView()
    private var groups: [StyledPillButton] = []
    private var steps: [StyledPillButton] = []
    private var switches: [CompactToggleSwitch] = []
    private var adjust: [StyledPillButton] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        wantsLayer = true
        clipsToBounds = true
        defaultCalendarButton.font = .systemFont(ofSize: 10, weight: .semibold)
        defaultCalendarButton.onClick = { [weak self] in self?.onSelectDefaultCalendar?() }
        addSubview(defaultCalendarButton)
        list.drawsBackground = false
        list.hasVerticalScroller = true
        list.scrollerStyle = .overlay
        list.autohidesScrollers = true
        list.documentView = document
        addSubview(list)
        permission.onClick = { [weak self] in self?.onRequestAccess?() }
        addSubview(permission)
        for i in 0..<4 {
            let toggle = CompactToggleSwitch()
            toggle.onToggle = { [weak self] enabled in
                guard let self else { return }
                if i == 3 { self.preferences.allDayEnabled = enabled }
                else { self.preferences.stages[i].enabled = enabled }
                self.commit()
            }
            addSubview(toggle)
            switches.append(toggle)
            guard i < 3 else { continue }
            let step = StyledPillButton()
            step.onClick = { [weak self] in
                guard let self else { return }
                self.editing = i
                self.draft = self.preferences.stages[i].minutes
                self.refresh()
            }
            addSubview(step)
            steps.append(step)
        }
        for (index, text) in [tr("−1 天", "−1 day"), tr("−1 时", "−1 hr"), tr("−1 分", "−1 min"), tr("+1 天", "+1 day"), tr("+1 时", "+1 hr"), tr("+1 分", "+1 min"), tr("取消", "Cancel"), tr("确定", "Done")].enumerated() {
            let button = StyledPillButton()
            button.titleText = text
            button.onClick = { [weak self] in
                guard let self, let editing = self.editing else { return }
                if index < 6 {
                    self.draft = min(10080, max(1, self.draft + [-1440,-60,-1,1440,60,1][index]))
                    self.needsDisplay = true
                } else {
                    self.editing = nil
                    if index == 7 {
                        self.preferences.stages[editing].minutes = self.draft
                        self.commit()
                    } else { self.refresh() }
                }
            }
            addSubview(button)
            adjust.append(button)
        }
        refresh()
    }

    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}

    func deactivate() {
        guard editing != nil else { return }
        editing = nil
        refresh()
    }

    func close() {
        deactivate()
    }

    func configure(theme: AppTheme, preferences: AgendaPreferences, calendars: [WritableCalendarOption],
                   selectedCalendar: WritableCalendarOption?, calendarCount: Int, auth: CalendarAuthState) {
        let sameSelected = selectedCalendar?.identifier == self.selectedCalendar?.identifier
        guard theme != self.theme || preferences != self.preferences || calendars != self.calendars
            || !sameSelected || calendarCount != self.calendarCount || auth != self.auth else { return }
        self.theme = theme
        self.preferences = preferences
        self.selectedCalendar = selectedCalendar
        self.calendarCount = calendarCount
        self.auth = auth
        if calendars != self.calendars {
            self.calendars = calendars
            groups.forEach { $0.removeFromSuperview() }
            groups = calendars.map { option in
                let button = StyledPillButton()
                button.toolTip = option.title
                button.dotColor = option.color
                button.onClick = { [weak self] in
                    guard let self else { return }
                    if !self.preferences.excludedCalendars.insert(option.identifier).inserted {
                        self.preferences.excludedCalendars.remove(option.identifier)
                    }
                    self.commit()
                }
                document.addSubview(button)
                return button
            }
        }
        refresh()
    }

    private func commit() {
        refresh()
        onChange?(preferences)
    }

    private func refresh() {
        let p = theme.palette
        defaultCalendarButton.bgColor = p.isDark ? .hex(0x2B2823) : p.inputBG
        defaultCalendarButton.borderColor = p.border
        defaultCalendarButton.textColor = p.primaryText
        defaultCalendarButton.useOutline(p, darkRadius: 6, paperWidth: 1)
        switch auth {
        case .authorized:
            if let cal = selectedCalendar {
                let suffix = calendarCount > 1 ? " ▾" : ""
                let clipped = cal.title.count > 8 ? String(cal.title.prefix(8)) + "…" : cal.title
                defaultCalendarButton.titleText = "\(clipped)\(suffix)"
                defaultCalendarButton.dotColor = cal.color
                defaultCalendarButton.toolTip = tr("默认写入日历：\(cal.title)", "Save to \(cal.title)")
            } else {
                defaultCalendarButton.titleText = tr("无可用日历", "No calendars")
                defaultCalendarButton.dotColor = nil
                defaultCalendarButton.toolTip = nil
            }
        case .notDetermined:
            defaultCalendarButton.titleText = tr("授权连接", "Allow access")
            defaultCalendarButton.dotColor = nil
            defaultCalendarButton.toolTip = nil
        case .denied:
            defaultCalendarButton.titleText = tr("前往开启", "Open Settings")
            defaultCalendarButton.dotColor = nil
            defaultCalendarButton.toolTip = nil
        }

        permission.style(theme, primary: true)
        permission.titleText = auth == .denied ? tr("前往系统设置", "Open System Settings") : tr("授权连接日历", "Allow Calendar access")
        permission.isHidden = auth == .authorized
        list.isHidden = calendars.isEmpty
        for (i, toggle) in switches.enumerated() {
            toggle.isHidden = editing != nil
            toggle.onColor = p.focusAccent
            toggle.offColor = p.isDark ? .hex(0x34312B) : p.inputBG
            toggle.knobOnColor = p.focusButtonText
            toggle.knobOffColor = p.isDark ? p.secondaryText : p.primaryText
            toggle.trackBorder = p.isDark ? nil : p.border
            toggle.isOn = i == 3 ? preferences.allDayEnabled : preferences.stages[i].enabled
        }
        for (i, step) in steps.enumerated() {
            step.isHidden = editing != nil
            step.style(theme, size: 9.8)
            step.titleText = AgendaPreferences.interval(preferences.stages[i].minutes) + " ▾"
        }
        for (i, button) in adjust.enumerated() {
            button.isHidden = editing == nil
            button.style(theme, primary: i == 7, size: 9.8)
        }
        for (option, button) in zip(calendars, groups) {
            let selected = !preferences.excludedCalendars.contains(option.identifier)
            button.style(theme, size: 9.8)
            if selected { button.bgColor = p.focusAccentSoft }
            button.titleText = (selected ? "✓ " : "□ ") + String(option.title.prefix(11)) + (option.title.count > 11 ? "…" : "")
            button.setAccessibilityLabel(option.title + (selected ? tr("，已参与提醒", ", alerts enabled") : tr("，未参与提醒", ", alerts disabled")))
        }
        needsLayout = true
        needsDisplay = true
    }

    private var split: CGFloat { floor(bounds.width * 0.53) }
    private var rowHeight: CGFloat { max(28, min(40, floor((bounds.height - 44) / 4))) }

    override func layout() {
        super.layout()
        let padX: CGFloat = 12
        let leftMaxX = split - 10
        let leftWidth = max(1, leftMaxX - padX)
        for (i, toggle) in switches.enumerated() {
            let y = 34 + rowHeight * (CGFloat(i) + 0.5)
            toggle.frame = CGRect(x: leftMaxX - 30, y: y - 9, width: 28, height: 18)
            if i < steps.count {
                let stepX = padX + 46
                steps[i].frame = CGRect(x: stepX, y: y - 10.5, width: max(48, toggle.frame.minX - stepX - 8), height: 21)
            }
        }
        for (i, button) in adjust.enumerated() {
            let cols = i < 6 ? 3 : 2
            let w = max(24, floor((leftWidth + 4) / CGFloat(cols)) - 4)
            let col = i < 6 ? i % 3 : i - 6
            button.frame = CGRect(x: padX + CGFloat(col) * (w + 4), y: 34 + rowHeight * CGFloat(i < 6 ? i / 3 + 1 : 3) + 2,
                                  width: w, height: max(20, rowHeight - 6))
        }

        let rightX = split + 11
        let rightW = max(1, bounds.width - rightX - padX)
        let calBtnW = min(116, max(76, rightW - 56))
        defaultCalendarButton.frame = CGRect(x: bounds.width - padX - calBtnW, y: 8, width: calBtnW, height: 22)

        list.frame = CGRect(x: rightX, y: 58, width: rightW, height: max(1, bounds.height - 80))
        permission.frame = CGRect(x: list.frame.midX - 54, y: list.frame.midY - 12, width: 108, height: 24)
        let w = max(1, list.contentSize.width)
        let groupHeight = min(29, max(24, floor(list.bounds.height / CGFloat(max(groups.count, 1)))))
        document.frame = CGRect(x: 0, y: 0, width: w, height: max(list.bounds.height, CGFloat(groups.count) * groupHeight))
        for (i, group) in groups.enumerated() {
            group.frame = CGRect(x: 0, y: CGFloat(i) * groupHeight, width: max(1, w - 6), height: groupHeight - 4)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let p = theme.palette
        if p.isDark { p.canvasBG.setFill(); bounds.fill() } else { PaperAppearance.draw(in: bounds) }
        let padX: CGFloat = 12
        let leftMaxX = split - 10
        let rightX = split + 11
        let rightW = max(1, bounds.width - rightX - padX)

        (p.isDark ? p.divider : p.border).setFill()
        CGRect(x: split, y: 10, width: p.isDark ? 1 : 2, height: max(0, bounds.height - 20)).fill()

        drawPanelLabel(tr("日程提醒", "Calendar alerts"), in: CGRect(x: padX + 1, y: 10, width: max(40, leftMaxX - padX), height: 18),
                       color: p.primaryText, size: 11.5, weight: .bold)

        // Right column top: Default write calendar + separator + monitored calendar groups
        drawPanelLabel(tr("默认写入", "Save to"), in: CGRect(x: rightX, y: 12, width: 54, height: 16),
                       color: p.secondaryText, size: 10.5, weight: .semibold)
        p.divider.setFill()
        CGRect(x: rightX, y: 36, width: rightW, height: 1).fill()
        drawPanelLabel(tr("参与提醒的日历", "Calendars with alerts"), in: CGRect(x: rightX, y: 41, width: rightW, height: 16),
                       color: p.primaryText, size: 10.8, weight: .bold)

        if editing != nil {
            drawPanelLabel(tr("提前 ", "Before ") + AgendaPreferences.interval(draft),
                           in: CGRect(x: padX, y: 38, width: max(40, leftMaxX - padX), height: 22),
                           color: p.primaryText, size: 13.5, weight: .bold, center: true)
        } else {
            for (i, text) in [tr("第一段", "First"), tr("第二段", "Second"), tr("第三段", "Third"), tr("全天 · 首次开电脑", "All-day · First use")].enumerated() {
                let y = 34 + rowHeight * CGFloat(i)
                p.divider.setFill()
                CGRect(x: padX, y: y, width: max(1, leftMaxX - padX), height: 1).fill()
                let labelW = i == 3 ? max(40, leftMaxX - padX - 36) : 44
                drawPanelLabel(text, in: CGRect(x: padX + 1, y: y + rowHeight / 2 - 7, width: labelW, height: 16),
                               color: p.primaryText, size: 10.5, weight: .medium)
            }
        }
        if calendars.isEmpty && auth == .authorized {
            drawPanelLabel(tr("暂无可参与提醒的日历", "No eligible calendars"), in: list.frame, color: p.mutedText, size: 10)
        }
        drawPanelLabel(tr("只提醒可写日历中的自建日程", "Alerts for your events in writable calendars"), in: CGRect(x: rightX, y: bounds.height - 19, width: rightW, height: 14),
                       color: p.mutedText, size: 9.2)
    }
}
