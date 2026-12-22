import AppKit

final class TodoView: FlippedView {
    var onRequestTextFocus: (() -> Void)?
    var onEditingChanged: ((Bool) -> Void)?
    var onPopoverFrameChanged: ((CGRect?) -> Void)?
    var onFocusTodo: ((TodoItem) -> Void)?

    private let todoStore: TodoStore
    private let calendarBridge: CalendarBridge
    private let frogImage: NSImage
    private var theme: AppTheme = .darkNotch

    // Left column (Today's Plan)
    private let carryButton = StyledPillButton()
    private let clearCompletedButton = StyledPillButton()
    private let todoScrollView = NSScrollView()
    private let todoListDocument = FlippedView()
    private var todoRowViews: [TodoRowView] = []
    private let newTodoInput = NotchTextField()
    private let newTime = StyledPillButton()
    private var draftDueDate: Date?
    private let strikeOverlay = FrogStrikeOverlayView()
    private var activeStrikeAnimations: [UUID: StrikeAnimState] = [:]
    private var strikeAnimTimer: Timer?

    // Right column (Mac Calendar + Inline Event Creator)
    private let toggleCreateCalButton = StyledPillButton()
    private let calScrollView = NSScrollView()
    private let calListDocument = FlippedView()
    private var calRowViews: [CalendarEventRowView] = []
    private let calStateButton = StyledPillButton()
    private var todayLabel = ""
    private var countLabel = ""

    private var isCreatingEvent = false
    private let createFormContainer = FlippedView()
    private let eventTitleInput = NotchTextField()
    private var selectedEventDate: Date = Date()
    private var isCustomDateSelected: Bool = false
    private var startMinutesOfDay: Int = 14 * 60
    private var endMinutesOfDay: Int = 15 * 60
    private var isAllDay: Bool = false
    private var createErrorText: String?

    private let pickerController = FloatingPickerController()
    private let dayBtn0 = StyledPillButton()
    private let dayBtn1 = StyledPillButton()
    private let dayBtn2 = StyledPillButton()
    private let dayBtnCustom = StyledPillButton()
    private let startTimeButton = StyledPillButton()
    private let endTimeButton = StyledPillButton()
    private let allDayButton = StyledPillButton()
    private let cancelEventButton = StyledPillButton()
    private let saveEventButton = StyledPillButton()

    private struct StrikeAnimState {
        let startTime: TimeInterval
        static let duration: TimeInterval = 0.82
    }

    init(todoStore: TodoStore, calendarBridge: CalendarBridge, frogImage: NSImage) {
        self.todoStore = todoStore
        self.calendarBridge = calendarBridge
        self.frogImage = frogImage
        super.init(frame: .zero)

        setupLeftColumn()
        setupRightColumn()
        reload()
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        strikeAnimTimer?.invalidate()
    }

    func dismissPickers() {
        pickerController.dismiss()
    }

    func applyTheme(_ theme: AppTheme) {
        self.theme = theme
        pickerController.dismiss()
        reload()
    }

    /// Triggers the left-to-right strikethrough animation for a task (e.g. when completed from FocusView).
    func animateCompletion(for itemID: UUID) {
        startStrikeAnimation(for: itemID)
    }

    private func setupLeftColumn() {
        clearCompletedButton.titleText = tr("清理", "Clear")
        clearCompletedButton.font = .systemFont(ofSize: 9.5, weight: .medium)
        clearCompletedButton.cornerRadius = 5
        clearCompletedButton.onClick = { [weak self] in self?.todoStore.clearCompleted() }
        addSubview(clearCompletedButton)
        carryButton.toolTip = tr("把往日未完成计划移到今天，保留提醒时间", "Move unfinished tasks to today and keep their alerts")
        carryButton.onClick = { [weak self] in self?.todoStore.carryForward() }
        addSubview(carryButton)

        todoScrollView.drawsBackground = false
        todoScrollView.hasVerticalScroller = true
        todoScrollView.scrollerStyle = .overlay
        todoScrollView.autohidesScrollers = true
        todoScrollView.borderType = .noBorder
        todoScrollView.documentView = todoListDocument
        addSubview(todoScrollView)

        newTodoInput.font = .systemFont(ofSize: 11, weight: .regular)
        newTodoInput.onRequestFocus = { [weak self] in self?.onRequestTextFocus?() }
        newTodoInput.onEditingChanged = { [weak self] editing in self?.onEditingChanged?(editing) }
        newTodoInput.onSubmit = { [weak self] text in
            guard let self else { return }
            self.pickerController.dismiss()
            if self.todoStore.add(title: text, dueAt: self.draftDueDate) != nil {
                self.draftDueDate = nil
                self.refreshDraftTime()
                self.newTodoInput.stringValue = ""
                DispatchQueue.main.async {
                    self.scrollTodoListToBottom()
                }
            }
        }
        addSubview(newTodoInput)
        newTime.onClick = { [weak self] in
            guard let self else { return }
            self.showTimePicker(for: nil, anchor: self.newTime)
        }
        addSubview(newTime)

        addSubview(strikeOverlay)
    }

    private func refreshDraftTime() {
        newTime.styleDueDate(draftDueDate, theme: theme)
        needsLayout = true
    }

    func refreshDueLabels() {
        todoRowViews.forEach { $0.refreshTime() }
    }

    private func showTimePicker(for item: TodoItem?, anchor: NSView) {
        let date = item == nil ? draftDueDate : item?.dueAt
        let picker = AgendaTimePicker(date: date, theme: theme)
        picker.onChoose = { [weak self] date in
            guard let self else { return }
            self.pickerController.dismiss()
            if let item {
                self.todoStore.setDueDate(id: item.id, date: date)
            } else {
                self.draftDueDate = date
                self.refreshDraftTime()
                self.onRequestTextFocus?()
                self.window?.makeFirstResponder(self.newTodoInput)
            }
        }
        pickerController.show(content: picker, size: AgendaTimePicker.size, anchoredTo: anchor)
    }

    private func setupRightColumn() {
        toggleCreateCalButton.iconKind = .plus
        toggleCreateCalButton.cornerRadius = 6
        toggleCreateCalButton.toolTip = tr("在窗口内新建日程并同步到 Mac 日历", "Create an event in Mac Calendar")
        toggleCreateCalButton.onClick = { [weak self] in self?.toggleCreateEventMode() }
        addSubview(toggleCreateCalButton)

        calScrollView.drawsBackground = false
        calScrollView.hasVerticalScroller = true
        calScrollView.scrollerStyle = .overlay
        calScrollView.autohidesScrollers = true
        calScrollView.borderType = .noBorder
        calScrollView.documentView = calListDocument
        addSubview(calScrollView)

        calStateButton.font = .systemFont(ofSize: 10.5, weight: .semibold)
        calStateButton.cornerRadius = 7
        calStateButton.onClick = { [weak self] in self?.handleCalendarStateAction() }
        addSubview(calStateButton)

        // Inline Calendar Event Creation Form
        createFormContainer.isHidden = true
        addSubview(createFormContainer)

        eventTitleInput.font = .systemFont(ofSize: 11, weight: .medium)
        eventTitleInput.onRequestFocus = { [weak self] in self?.onRequestTextFocus?() }
        eventTitleInput.onEditingChanged = { [weak self] editing in self?.onEditingChanged?(editing) }
        eventTitleInput.onSubmit = { [weak self] _ in self?.submitNewCalendarEvent() }
        eventTitleInput.onCancelEdit = { [weak self] in self?.closeCreateEventMode() }
        createFormContainer.addSubview(eventTitleInput)

        pickerController.onFrameChanged = { [weak self] frame in
            self?.onPopoverFrameChanged?(frame)
        }

        dayBtn0.titleText = tr("今天", "Today")
        dayBtn1.titleText = tr("明天", "Tomorrow")
        dayBtn2.titleText = tr("后天", "In 2 days")
        dayBtnCustom.titleText = tr("选日 ▾", "Date ▾")
        for (idx, btn) in [dayBtn0, dayBtn1, dayBtn2, dayBtnCustom].enumerated() {
            btn.font = .systemFont(ofSize: 9.8, weight: .semibold)
            btn.cornerRadius = 6
            btn.onClick = { [weak self] in
                guard let self else { return }
                if idx < 3 {
                    self.pickerController.dismiss()
                    self.isCustomDateSelected = false
                    self.selectedEventDate = Calendar.current.date(byAdding: .day, value: idx, to: Date()) ?? Date()
                    self.createErrorText = nil
                    self.updateCreateFormAppearance()
                } else {
                    self.openDatePickerPopup()
                }
            }
            createFormContainer.addSubview(btn)
        }

        for btn in [startTimeButton, endTimeButton] {
            btn.font = .monospacedDigitSystemFont(ofSize: 10.2, weight: .semibold)
            btn.cornerRadius = 6
            btn.onClick = { [weak self] in
                guard let self else { return }
                self.isAllDay = false
                self.updateCreateFormAppearance()
                self.openTimeRangePickerPopup(anchor: btn)
            }
            createFormContainer.addSubview(btn)
        }

        allDayButton.titleText = tr("全天", "All day")
        allDayButton.font = .systemFont(ofSize: 9.8, weight: .semibold)
        allDayButton.cornerRadius = 6
        allDayButton.onClick = { [weak self] in
            guard let self else { return }
            self.pickerController.dismiss()
            self.isAllDay.toggle()
            self.updateCreateFormAppearance()
        }
        createFormContainer.addSubview(allDayButton)

        cancelEventButton.titleText = tr("取消", "Cancel")
        cancelEventButton.font = .systemFont(ofSize: 10.5, weight: .semibold)
        cancelEventButton.cornerRadius = 7
        cancelEventButton.onClick = { [weak self] in self?.closeCreateEventMode() }
        createFormContainer.addSubview(cancelEventButton)

        saveEventButton.titleText = tr("写入 Mac 日历", "Save to Calendar")
        saveEventButton.font = .systemFont(ofSize: 10.5, weight: .bold)
        saveEventButton.cornerRadius = 7
        saveEventButton.onClick = { [weak self] in self?.submitNewCalendarEvent() }
        createFormContainer.addSubview(saveEventButton)
    }

    func reload() {
        let p = theme.palette

        // Left column styling
        let items = todoStore.visibleItems
        let completed = items.filter(\.isCompleted).count
        let dateFmt = DateFormatter()
        dateFmt.locale = AppLanguage.current.locale
        dateFmt.dateFormat = tr("M月d日", "MMM d")
        todayLabel = dateFmt.string(from: Date())
        countLabel = "\(completed) / \(items.count)"
        let count = todoStore.carryCount
        carryButton.isHidden = count == 0
        carryButton.titleText = tr("顺延 \(count)", "Move \(count)")
        carryButton.style(theme, size: 9.5)
        clearCompletedButton.isHidden = completed == 0
        clearCompletedButton.bgColor = p.cardBG
        clearCompletedButton.borderColor = p.border
        clearCompletedButton.textColor = p.secondaryText
        clearCompletedButton.useOutline(p, darkRadius: 5, paperWidth: 1)

        refreshDraftTime()
        newTodoInput.textColor = p.primaryText
        newTodoInput.placeholderAttributedString = NSAttributedString(
            string: tr("+ 添加一条今日计划…", "+ Add a task…"),
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: p.mutedText]
        )

        rebuildTodoRows(items)

        // Right column styling
        toggleCreateCalButton.iconKind = isCreatingEvent ? .close : .plus
        toggleCreateCalButton.bgColor = isCreatingEvent ? p.todoAccent : (p.isDark ? p.todoAccentSoft : p.inputBG)
        toggleCreateCalButton.borderColor = isCreatingEvent && p.isDark ? p.todoAccent : p.todoAccentBorder
        toggleCreateCalButton.textColor = isCreatingEvent ? p.checkMarkColor : (p.isDark ? .hex(0xA4D8C6) : p.primaryText)
        toggleCreateCalButton.useOutline(p, darkRadius: 6)

        let showCalList = !isCreatingEvent && calendarBridge.authState == .authorized && !calendarBridge.upcomingEvents.isEmpty
        calScrollView.isHidden = !showCalList
        createFormContainer.isHidden = !isCreatingEvent

        let showCalEmptyOrAuth = !isCreatingEvent && !showCalList
        calStateButton.isHidden = !showCalEmptyOrAuth
        calStateButton.bgColor = p.todoAccentSoft
        calStateButton.borderColor = p.todoAccentBorder
        calStateButton.textColor = p.isDark ? .hex(0xA8DCCB) : p.primaryText
        calStateButton.useOutline(p, darkRadius: 7)
        switch calendarBridge.authState {
        case .notDetermined:
            calStateButton.titleText = tr("授权连接系统日历", "Allow Calendar access")
        case .denied:
            calStateButton.titleText = tr("前往系统设置开启", "Open System Settings")
        case .authorized:
            calStateButton.titleText = tr("+ 新建一条日程", "+ New event")
        }

        rebuildCalendarRows()
        updateCreateFormAppearance()
        needsLayout = true
        needsDisplay = true
    }

    private func rebuildTodoRows(_ items: [TodoItem]) {
        todoRowViews.forEach { $0.removeFromSuperview() }
        todoRowViews.removeAll()

        for item in items {
            let row = TodoRowView(item: item)
            let animProgress = currentStrikeProgress(for: item)
            row.update(item: item, theme: theme, strikeProgress: animProgress,
                       isAnimatingStrike: activeStrikeAnimations[item.id] != nil)
            row.onToggle = { [weak self] in
                guard let self else { return }
                let nowDone = self.todoStore.toggle(id: item.id)
                if nowDone {
                    self.startStrikeAnimation(for: item.id)
                } else {
                    self.activeStrikeAnimations.removeValue(forKey: item.id)
                    self.updateStrikeOverlayFrames()
                }
            }
            row.onSetTime = { [weak self] anchor in
                self?.showTimePicker(for: item, anchor: anchor)
            }
            row.onFocus = { [weak self] in
                self?.onFocusTodo?(item)
            }
            row.onDelete = { [weak self] in
                self?.activeStrikeAnimations.removeValue(forKey: item.id)
                self?.todoStore.delete(id: item.id)
            }
            todoRowViews.append(row)
            todoListDocument.addSubview(row)
        }
        layoutTodoRows()
    }

    private func rebuildCalendarRows() {
        // Adding a task should not remove a hovered row from under the pointer.
        if calRowViews.map(\.event) == calendarBridge.upcomingEvents {
            calRowViews.forEach { $0.update(theme: theme) }
            return
        }
        calRowViews.forEach { $0.removeFromSuperview() }
        calRowViews.removeAll()

        for event in calendarBridge.upcomingEvents {
            let row = CalendarEventRowView(event: event)
            row.update(theme: theme)
            row.onAddToToday = { [weak self] in
                self?.todoStore.add(title: event.title)
            }
            row.onOpenInCalendar = { [weak self] in
                self?.calendarBridge.openInCalendarApp(event)
            }
            calRowViews.append(row)
            calListDocument.addSubview(row)
        }
        layoutCalendarRows()
    }

    private func updateCreateFormAppearance() {
        let p = theme.palette
        eventTitleInput.textColor = p.primaryText
        eventTitleInput.placeholderAttributedString = NSAttributedString(
            string: tr("输入事件名称（如：组会、交报告）", "Event title"),
            attributes: [.font: NSFont.systemFont(ofSize: 10.5), .foregroundColor: p.mutedText]
        )

        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let chosen = cal.startOfDay(for: selectedEventDate)
        let dayDiff = cal.dateComponents([.day], from: today, to: chosen).day ?? 0
        let matchesQuick = !isCustomDateSelected && (0...2).contains(dayDiff)

        let customTitle: String
        if !matchesQuick {
            let curYear = cal.component(.year, from: Date())
            let selYear = cal.component(.year, from: selectedEventDate)
            let fmt = DateFormatter()
            fmt.locale = AppLanguage.current.locale
            fmt.dateFormat = selYear == curYear ? "M/d" : "yy/M/d"
            customTitle = fmt.string(from: selectedEventDate)
        } else {
            customTitle = tr("选日 ▾", "Date ▾")
        }
        dayBtnCustom.titleText = customTitle

        let btns = [dayBtn0, dayBtn1, dayBtn2, dayBtnCustom]
        for (idx, btn) in btns.enumerated() {
            let sel = (idx < 3 && matchesQuick && dayDiff == idx) || (idx == 3 && !matchesQuick)
            btn.bgColor = sel ? p.todoAccentSoft : p.cardBG
            btn.borderColor = sel ? p.todoAccentBorder : p.border
            btn.textColor = sel ? (p.isDark ? .hex(0xA4D8C6) : p.primaryText) : p.secondaryText
        }

        startTimeButton.titleText = String(format: "%02d:%02d", startMinutesOfDay / 60, startMinutesOfDay % 60)
        endTimeButton.titleText = String(format: "%02d:%02d", endMinutesOfDay / 60, endMinutesOfDay % 60)
        for btn in [startTimeButton, endTimeButton] {
            btn.bgColor = isAllDay ? p.cardBG.withAlphaComponent(0.5) : p.cardBG
            btn.borderColor = isAllDay ? p.border.withAlphaComponent(0.5) : p.border
            btn.textColor = isAllDay ? p.mutedText : p.primaryText
        }

        allDayButton.bgColor = isAllDay ? p.todoAccentSoft : p.cardBG
        allDayButton.borderColor = isAllDay ? p.todoAccentBorder : p.border
        allDayButton.textColor = isAllDay ? (p.isDark ? .hex(0xA4D8C6) : p.primaryText) : p.secondaryText

        cancelEventButton.bgColor = p.cardBG
        cancelEventButton.borderColor = p.border
        cancelEventButton.textColor = p.secondaryText

        saveEventButton.bgColor = p.todoAccent
        saveEventButton.hoverBGColor = p.todoAccent.blended(withFraction: 0.1, of: .black)
        saveEventButton.borderColor = p.isDark ? p.todoAccent : p.border
        saveEventButton.textColor = p.checkMarkColor
        for button in [dayBtn0, dayBtn1, dayBtn2, dayBtnCustom, startTimeButton, endTimeButton, allDayButton] {
            button.useOutline(p, darkRadius: 6, paperWidth: 1)
        }
        cancelEventButton.useOutline(p, darkRadius: 7)
        saveEventButton.useOutline(p, darkRadius: 7, paperShadow: 1)

        needsDisplay = true
    }

    // MARK: - Layout

    private var leftColRect: CGRect {
        let padX: CGFloat = 15
        let gap: CGFloat = 15
        let w = floor((bounds.width - padX * 2 - gap) * (theme.palette.isDark ? 0.56 : 0.5))
        return CGRect(x: padX, y: 8, width: w, height: bounds.height - 18)
    }

    private var rightColRect: CGRect {
        let l = leftColRect
        let padX: CGFloat = 15
        let gap: CGFloat = 15
        return CGRect(x: l.maxX + gap, y: 8, width: max(0, bounds.width - l.maxX - gap - padX), height: bounds.height - 18)
    }

    override func layout() {
        super.layout()
        let l = leftColRect
        let r = rightColRect

        let countWidth = ceil((countLabel as NSString).size(withAttributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold)]).width) + 16
        clearCompletedButton.frame = CGRect(x: l.maxX - countWidth - 32, y: l.minY, width: 32, height: 18)
        let edge = clearCompletedButton.isHidden ? l.maxX - countWidth : clearCompletedButton.frame.minX - 3
        carryButton.frame = CGRect(x:edge - 48, y:l.minY, width:48, height:18)

        let inputH: CGFloat = 27
        let listTop = l.minY + 23
        let listH = max(40, l.maxY - listTop - inputH - 6)
        todoScrollView.frame = CGRect(x: l.minX, y: listTop, width: l.width, height: listH)
        layoutTodoRows()

        let inputY = l.maxY - inputH
        let timeWidth: CGFloat = draftDueDate == nil ? 22 : 55
        newTime.frame = CGRect(x: l.maxX - timeWidth - 5, y: inputY + 4, width: timeWidth, height: 19)
        newTodoInput.frame = CGRect(x: l.minX + 9, y: inputY + 5, width: max(40, l.width - timeWidth - 21), height: 18)

        strikeOverlay.frame = todoScrollView.frame

        // Right column
        toggleCreateCalButton.frame = CGRect(x: r.maxX - 20, y: r.minY - 1, width: 20, height: 20)
        let calTop = r.minY + 23
        let calH = max(40, r.maxY - calTop)
        calScrollView.frame = CGRect(x: r.minX, y: calTop, width: r.width, height: calH)
        layoutCalendarRows()

        calStateButton.frame = CGRect(x: r.midX - 58, y: calTop + calH - 34, width: 116, height: 25)

        // Create event form inside right column
        createFormContainer.frame = CGRect(x: r.minX, y: calTop, width: r.width, height: calH)
        let fw = createFormContainer.bounds.width
        let pad: CGFloat = 9
        let innerW = max(60, fw - pad * 2)

        eventTitleInput.frame = CGRect(x: pad + 7, y: pad + 4, width: innerW - 14, height: 18)

        let dayY = pad + 31
        let dayGap: CGFloat = 4
        let dayW = floor((innerW - dayGap * 3) / 4)
        for (idx, btn) in [dayBtn0, dayBtn1, dayBtn2, dayBtnCustom].enumerated() {
            btn.frame = CGRect(x: pad + CGFloat(idx) * (dayW + dayGap), y: dayY, width: dayW, height: 22)
        }

        let timeY = dayY + 28
        let allDayW: CGFloat = 40
        let dashSpace: CGFloat = 14
        let availTimeW = max(84, innerW - allDayW - 6 - dashSpace)
        let eachTimeW = floor(availTimeW / 2)
        startTimeButton.frame = CGRect(x: pad, y: timeY, width: eachTimeW, height: 22)
        endTimeButton.frame = CGRect(x: startTimeButton.frame.maxX + dashSpace, y: timeY, width: eachTimeW, height: 22)
        allDayButton.frame = CGRect(x: fw - pad - allDayW, y: timeY, width: allDayW, height: 22)

        let actY = createFormContainer.bounds.height - pad - 25
        let cancelW: CGFloat = 46
        cancelEventButton.frame = CGRect(x: pad, y: actY, width: cancelW, height: 25)
        saveEventButton.frame = CGRect(x: pad + cancelW + 6, y: actY, width: max(60, innerW - cancelW - 6), height: 25)

        updateStrikeOverlayFrames()
    }

    private func layoutTodoRows() {
        let width = max(60, todoScrollView.contentSize.width)
        let rowH: CGFloat = theme.palette.isDark ? 28 : 31
        let gap: CGFloat = theme.palette.isDark ? 5 : 0
        var y: CGFloat = 0
        for row in todoRowViews {
            row.frame = CGRect(x: 0, y: y, width: width, height: rowH)
            y += rowH + gap
        }
        let docH = max(todoScrollView.bounds.height, y)
        todoListDocument.frame = CGRect(x: 0, y: 0, width: width, height: docH)
    }

    private func layoutCalendarRows() {
        let width = max(60, calScrollView.contentSize.width)
        let rowH: CGFloat = theme.palette.isDark ? 43 : 46
        let gap: CGFloat = theme.palette.isDark ? 6 : 0
        var y: CGFloat = 0
        for row in calRowViews {
            row.frame = CGRect(x: 0, y: y, width: width, height: rowH)
            y += rowH + gap
        }
        let docH = max(calScrollView.bounds.height, y)
        calListDocument.frame = CGRect(x: 0, y: 0, width: width, height: docH)
    }

    private func scrollTodoListToBottom() {
        let maxY = max(0, todoListDocument.frame.height - todoScrollView.contentView.bounds.height)
        todoScrollView.contentView.scroll(to: CGPoint(x: 0, y: maxY))
        todoScrollView.reflectScrolledClipView(todoScrollView.contentView)
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        let p = theme.palette
        if p.isDark {
            p.canvasBG.setFill()
            bounds.fill()
        } else {
            PaperAppearance.draw(in: bounds)
        }

        let l = leftColRect
        let r = rightColRect

        // Center vertical divider
        let divX = l.maxX + (r.minX - l.maxX) / 2
        (p.isDark ? p.divider : p.border).setFill()
        let dividerWidth: CGFloat = p.isDark ? 1 : 2
        CGRect(x: divX - dividerWidth / 2, y: l.minY + 4, width: dividerWidth, height: l.height - 8).fill()
        if !p.isDark {
            CGRect(x: l.minX, y: todoScrollView.frame.minY - 2, width: l.width, height: 2).fill()
            if !isCreatingEvent && !calScrollView.isHidden {
                CGRect(x: r.minX, y: calScrollView.frame.minY - 2, width: r.width, height: 2).fill()
            }
        }

        // Left header: 今日计划 + date + completion badge
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .bold),
            .foregroundColor: p.primaryText
        ]
        (tr("今日计划", "Today's Tasks") as NSString).draw(at: CGPoint(x: l.minX + 2, y: l.minY + 1), withAttributes: titleAttrs)

        let subAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10, weight: .regular),
            .foregroundColor: p.mutedText
        ]
        let headerEnd = !carryButton.isHidden ? carryButton.frame.minX : clearCompletedButton.frame.minX
        if headerEnd > l.minX + 104 {
            (todayLabel as NSString).draw(at: CGPoint(x: l.minX + 56, y: l.minY + 3), withAttributes: subAttrs)
        }

        let countText = countLabel
        let countAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold),
            .foregroundColor: p.isDark ? NSColor.hex(0xA1D5C3) : p.primaryText
        ]
        let cSize = (countText as NSString).size(withAttributes: countAttrs)
        let pillRect = CGRect(x: l.maxX - cSize.width - 12, y: l.minY + 1, width: cSize.width + 12, height: 16)
        p.todoAccentSoft.setFill()
        let badgeRadius: CGFloat = p.isDark ? 8 : 0
        NSBezierPath(roundedRect: pillRect, xRadius: badgeRadius, yRadius: badgeRadius).fill()
        (countText as NSString).draw(at: CGPoint(x: pillRect.minX + 6, y: pillRect.minY + 1.5), withAttributes: countAttrs)

        // Left empty hint if no tasks yet
        if todoRowViews.isEmpty {
            let emptyAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11, weight: .regular),
                .foregroundColor: p.mutedText
            ]
            let msg = tr("还没有今日计划，在下方输入回车添加", "Type below and press Return to add a task") as NSString
            let s = msg.size(withAttributes: emptyAttrs)
            msg.draw(at: CGPoint(x: l.midX - s.width / 2, y: todoScrollView.frame.midY - s.height / 2), withAttributes: emptyAttrs)
        }

        // Bottom input box shell
        let inputBox = CGRect(x: l.minX, y: l.maxY - 27, width: l.width, height: 27)
        let inputRadius: CGFloat = p.isDark ? 8 : 0
        let inputPath = NSBezierPath(roundedRect: inputBox, xRadius: inputRadius, yRadius: inputRadius)
        p.inputBG.setFill()
        inputPath.fill()
        p.border.setStroke()
        inputPath.lineWidth = p.isDark ? 1 : 1.5
        inputPath.stroke()

        // Right header: 近期日程 / 新建日历事件
        let rightTitle = isCreatingEvent ? tr("新建日历事件", "New Event") : tr("近期日程", "Upcoming Events")
        (rightTitle as NSString).draw(at: CGPoint(x: r.minX + 2, y: r.minY + 1), withAttributes: titleAttrs)

        if !isCreatingEvent && calendarBridge.authState == .authorized {
            let shownCount = min(3, calendarBridge.upcomingEvents.count)
            let statusText = shownCount > 0 ? tr("Mac 日历 · \(calendarBridge.upcomingEvents.count) 条", "Mac Calendar · \(calendarBridge.upcomingEvents.count)") : tr("Mac 日历", "Mac Calendar")
            let statusAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 9.5, weight: .medium),
                .foregroundColor: p.isDark ? NSColor.hex(0x93BFA9) : p.mutedText
            ]
            let sSize = (statusText as NSString).size(withAttributes: statusAttrs)
            let sx = toggleCreateCalButton.frame.minX - sSize.width - 7
            let titleWidth = (rightTitle as NSString).size(withAttributes: titleAttrs).width
            if sx > r.minX + titleWidth + 12 {
                NSColor.hex(0x63BD93).setFill()
                NSBezierPath(ovalIn: CGRect(x: sx - 9, y: r.minY + 6.5, width: 5, height: 5)).fill()
                (statusText as NSString).draw(at: CGPoint(x: sx, y: r.minY + 3), withAttributes: statusAttrs)
            }
        }

        // Right column empty / unauthorized placeholder card
        if !isCreatingEvent && calScrollView.isHidden {
            let box = calScrollView.frame
            let radius: CGFloat = p.isDark ? 10 : 0
            let boxPath = NSBezierPath(roundedRect: box, xRadius: radius, yRadius: radius)
            p.cardBG.setFill()
            boxPath.fill()
            p.border.setStroke()
            boxPath.lineWidth = 1
            boxPath.stroke()

            if let ctx = NSGraphicsContext.current {
                ctx.saveGraphicsState()
                ctx.imageInterpolation = .none
                frogImage.draw(in: CGRect(x: box.midX - 15, y: box.minY + 14, width: 30, height: 30),
                               from: .zero, operation: .sourceOver, fraction: 0.92,
                               respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
                ctx.restoreGraphicsState()
            }

            let hAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold),
                .foregroundColor: p.primaryText
            ]
            let dAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10, weight: .regular),
                .foregroundColor: p.secondaryText
            ]
            let heading: String
            let detail: String
            switch calendarBridge.authState {
            case .notDetermined:
                heading = tr("连接 Mac 系统日历", "Connect Mac Calendar")
                detail = tr("查看最近 3 条日程，也支持直接新建", "See the next three events or add one here")
            case .denied:
                heading = tr("未获得日历权限", "Calendar access is off")
                detail = tr("请在系统设置 → 隐私与安全性中开启", "Allow access in Privacy & Security")
            case .authorized:
                heading = tr("未来暂无日历日程", "No upcoming events")
                detail = tr("安心专注，或点下方直接新建一条", "Add an event below")
            }
            let hs = (heading as NSString).size(withAttributes: hAttrs)
            let ds = (detail as NSString).size(withAttributes: dAttrs)
            (heading as NSString).draw(at: CGPoint(x: box.midX - hs.width / 2, y: box.minY + 51), withAttributes: hAttrs)
            (detail as NSString).draw(at: CGPoint(x: box.midX - ds.width / 2, y: box.minY + 69), withAttributes: dAttrs)
        }

        // Right column inline event creator background & time readout
        if isCreatingEvent {
            let box = createFormContainer.frame
            let radius: CGFloat = p.isDark ? 10 : 0
            let fieldRadius: CGFloat = p.isDark ? 7 : 0
            let cardPath = NSBezierPath(roundedRect: box, xRadius: radius, yRadius: radius)
            p.inputBG.setFill()
            cardPath.fill()
            p.todoAccentBorder.setStroke()
            cardPath.lineWidth = p.isDark ? 1.1 : 2
            cardPath.stroke()

            // Title input field outline
            let titleFieldBox = CGRect(x: box.minX + 9, y: box.minY + 9, width: box.width - 18, height: 25)
            p.cardBG.setFill()
            NSBezierPath(roundedRect: titleFieldBox, xRadius: fieldRadius, yRadius: fieldRadius).fill()
            p.border.setStroke()
            let tfPath = NSBezierPath(roundedRect: titleFieldBox, xRadius: fieldRadius, yRadius: fieldRadius)
            tfPath.lineWidth = 1
            tfPath.stroke()

            // Dash separator between startTimeButton and endTimeButton
            let dashAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                .foregroundColor: isAllDay ? p.mutedText.withAlphaComponent(0.5) : p.secondaryText
            ]
            let dashX = box.minX + startTimeButton.frame.maxX + 3.5
            let dashY = box.minY + startTimeButton.frame.minY + 3.5
            ("–" as NSString).draw(at: CGPoint(x: dashX, y: dashY), withAttributes: dashAttrs)

            // Calendar target hint or validation error
            let noteText: String
            let noteColor: NSColor
            if let err = createErrorText {
                noteText = err
                noteColor = p.dangerText
            } else if let cal = calendarBridge.selectedWritableCalendar {
                noteText = tr("将写入「\(cal.title)」日历并同步 Mac 日历", "Saves to “\(cal.title)” in Calendar")
                noteColor = p.mutedText
            } else {
                noteText = tr("保存时将同步写入 Mac 系统日历", "Saves to Mac Calendar")
                noteColor = p.mutedText
            }
            let noteAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 9.2, weight: .regular),
                .foregroundColor: noteColor
            ]
            (noteText as NSString).draw(at: CGPoint(x: box.minX + 10, y: box.minY + cancelEventButton.frame.minY - 15),
                                        withAttributes: noteAttrs)
        }
    }

    // MARK: - Frog Strikethrough Animation Pipeline

    private func startStrikeAnimation(for itemID: UUID) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        activeStrikeAnimations[itemID] = StrikeAnimState(startTime: ProcessInfo.processInfo.systemUptime)
        if strikeAnimTimer == nil {
            let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.stepStrikeAnimations() }
            }
            strikeAnimTimer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
        stepStrikeAnimations()
    }

    private func stepStrikeAnimations() {
        let now = ProcessInfo.processInfo.systemUptime
        var finished: [UUID] = []
        for (id, anim) in activeStrikeAnimations {
            if now - anim.startTime >= StrikeAnimState.duration {
                finished.append(id)
            }
        }
        for id in finished { activeStrikeAnimations.removeValue(forKey: id) }

        for row in todoRowViews {
            let progress = currentStrikeProgress(for: row.item)
            row.updateStrikeProgress(progress, isAnimating: activeStrikeAnimations[row.item.id] != nil)
        }
        updateStrikeOverlayFrames()

        if activeStrikeAnimations.isEmpty {
            strikeAnimTimer?.invalidate()
            strikeAnimTimer = nil
        }
    }

    private func currentStrikeProgress(for item: TodoItem) -> CGFloat {
        guard item.isCompleted else { return 0 }
        guard let anim = activeStrikeAnimations[item.id] else { return 1 }
        let raw = min(1, max(0, (ProcessInfo.processInfo.systemUptime - anim.startTime) / StrikeAnimState.duration))
        return CGFloat(raw * raw * (3 - 2 * raw))
    }

    private func updateStrikeOverlayFrames() {
        var frames: [FrogStrikeFrame] = []
        for row in todoRowViews {
            guard activeStrikeAnimations[row.item.id] != nil else { continue }
            let progress = row.strikeProgress
            let localLine = row.strikethroughLinePoints()
            let startInOverlay = strikeOverlay.convert(localLine.start, from: row)
            let endInOverlay = strikeOverlay.convert(localLine.end, from: row)
            frames.append(FrogStrikeFrame(itemID: row.item.id, lineStart: startInOverlay,
                                          lineEnd: endInOverlay, progress: progress))
        }
        strikeOverlay.activeFrames = frames
        strikeOverlay.accentColor = theme.palette.focusAccent
        strikeOverlay.needsDisplay = true
    }

    // MARK: - Inline Calendar Creation Actions

    private func toggleCreateEventMode() {
        if isCreatingEvent {
            closeCreateEventMode()
        } else {
            openCreateEventMode()
        }
    }

    private func openCreateEventMode() {
        if calendarBridge.authState == .notDetermined {
            calendarBridge.requestAccess { [weak self] granted in
                guard let self else { return }
                if granted {
                    self.enterCreateForm()
                }
            }
            return
        }
        if calendarBridge.authState == .denied {
            calendarBridge.openSystemCalendarPrivacySettings()
            return
        }
        enterCreateForm()
    }

    private func enterCreateForm() {
        isCreatingEvent = true
        createErrorText = nil
        selectedEventDate = Date()
        isCustomDateSelected = false
        isAllDay = false
        let currentHour = Calendar.current.component(.hour, from: Date())
        let startH = min(22, currentHour + 1)
        startMinutesOfDay = startH * 60
        endMinutesOfDay = min(23 * 60 + 55, (startH + 1) * 60)
        eventTitleInput.stringValue = ""
        reload()
        onRequestTextFocus?()
        window?.makeFirstResponder(eventTitleInput)
    }

    private func closeCreateEventMode() {
        pickerController.dismiss()
        isCreatingEvent = false
        createErrorText = nil
        window?.makeFirstResponder(nil)
        onEditingChanged?(false)
        reload()
    }

    private func openDatePickerPopup() {
        let picker = DateCalendarPickerView(selectedDate: selectedEventDate, theme: theme)
        picker.onSelectDate = { [weak self] date in
            guard let self else { return }
            self.selectedEventDate = date
            self.isCustomDateSelected = true
            self.createErrorText = nil
            self.pickerController.dismiss()
            self.updateCreateFormAppearance()
        }
        picker.onDismiss = { [weak self] in self?.pickerController.dismiss() }
        pickerController.show(content: picker, size: CGSize(width: 244, height: 242), anchoredTo: dayBtnCustom)
    }

    private func openTimeRangePickerPopup(anchor: NSView) {
        let picker = TimeRangePickerView(startMinutes: startMinutesOfDay, endMinutes: endMinutesOfDay, theme: theme)
        picker.onRangeChanged = { [weak self] startM, endM in
            guard let self else { return }
            self.startMinutesOfDay = startM
            self.endMinutesOfDay = endM
            self.createErrorText = nil
            self.updateCreateFormAppearance()
        }
        picker.onDone = { [weak self] in self?.pickerController.dismiss() }
        pickerController.show(content: picker, size: CGSize(width: 252, height: 186), anchoredTo: anchor)
    }

    private func submitNewCalendarEvent() {
        pickerController.dismiss()
        let title = eventTitleInput.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            createErrorText = tr("请先输入日程名称", "Enter an event title")
            needsDisplay = true
            return
        }
        let duration = max(5, endMinutesOfDay - startMinutesOfDay)
        do {
            try calendarBridge.createEvent(
                title: title,
                day: selectedEventDate,
                isAllDay: isAllDay,
                startHour: startMinutesOfDay / 60,
                startMinute: startMinutesOfDay % 60,
                durationMinutes: duration
            )
            closeCreateEventMode()
        } catch {
            createErrorText = error.localizedDescription
            needsDisplay = true
        }
    }

    private func handleCalendarStateAction() {
        switch calendarBridge.authState {
        case .notDetermined:
            calendarBridge.requestAccess()
        case .denied:
            calendarBridge.openSystemCalendarPrivacySettings()
        case .authorized:
            enterCreateForm()
        }
    }
}

/// The pencil tip follows the exact text baseline used by TodoRowView.
final class FrogStrikeOverlayView: FlippedView {
    var activeFrames: [FrogStrikeFrame] = []
    var accentColor: NSColor = .hex(0xF4C858)

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.clip(to: bounds)
        for frame in activeFrames {
            let alpha = min(1, frame.progress * 14, (1 - frame.progress) * 8)
            guard alpha > 0 else { continue }
            let distance = frame.currentTip.x - frame.lineStart.x
            let swing = sin(distance * .pi / 17)
            let bounce = abs(swing) * 1.5
            ctx.saveGState()
            ctx.translateBy(x: frame.currentTip.x, y: frame.currentTip.y)
            ctx.setAlpha(alpha)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            ctx.setLineCap(.round)
            let outline = NSColor.hex(0x603715)
            let gold = NSColor.hex(0xFAC04A)
            func line(_ a: CGPoint, _ b: CGPoint, _ width: CGFloat, _ color: NSColor) {
                ctx.setStrokeColor(color.cgColor)
                ctx.setLineWidth(width)
                ctx.move(to: a)
                ctx.addLine(to: b)
                ctx.strokePath()
            }
            func oval(_ x:CGFloat, _ y:CGFloat, _ w:CGFloat, _ h:CGFloat, _ fill:NSColor, border:Bool = false) {
                let box = CGRect(x:x-w/2, y:y-h/2, width:w, height:h)
                ctx.setFillColor(fill.cgColor)
                ctx.fillEllipse(in:box)
                if border {
                    ctx.setStrokeColor(outline.cgColor)
                    ctx.setLineWidth(0.95)
                    ctx.strokeEllipse(in:box)
                }
            }
            for side: CGFloat in [-1, 1] {
                let stride = side * swing
                let hip = CGPoint(x:-5 + side, y:5-bounce)
                let foot = CGPoint(x:-5 + stride*6, y:10-3*max(0,-stride)-bounce)
                line(hip,foot,3.9,outline)
                line(hip,foot,2,side < 0 ? gold : NSColor.hex(0xCF8324))
            }
            oval(-5, 1-bounce, 13, 14, gold, border:true)
            oval(-3, 2-bounce, 8, 9, .hex(0xFFDBAB))
            oval(-3, -5-bounce, 12, 10, gold, border:true)
            oval(-1, -6-bounce, 5, 5, .hex(0x869C39))
            oval(-0.6, -6-bounce, 2.8, 3.1, .hex(0x302012))
            oval(-1, -6.5-bounce, 1, 1, .white)
            line(CGPoint(x:-1,y:-2-bounce),CGPoint(x:2,y:-2-bounce),1,outline)
            let hand = CGPoint(x:-8 + swing*3, y:3-bounce)
            line(CGPoint(x:-7,y:0-bounce), hand, 3.8, outline)
            line(CGPoint(x:-7,y:0-bounce), hand, 2.1, gold)
            let pencil = CGPoint(x:6, y:-6-bounce)
            line(.zero, pencil, 3.2, outline)
            line(CGPoint(x:1,y:-1), pencil, 1.6, accentColor)
            oval(2, -1-bounce/2, 3.5, 3.5, gold, border:true)
            ctx.endTransparencyLayer()
            ctx.restoreGState()
        }
    }
}

private extension StyledPillButton {
    func styleDueDate(_ date: Date?, theme: AppTheme) {
        let p = theme.palette
        let overdue = date.map { $0 <= Date() } ?? false
        iconKind = .bell
        titleText = date.map(AgendaAlert.clock) ?? ""
        font = .monospacedDigitSystemFont(ofSize: 9, weight: .semibold)
        bgColor = overdue ? (p.isDark ? .hex(0x59341D) : .hex(0xFFE0BF)) : (date == nil ? p.cardBG : p.focusAccentSoft)
        textColor = overdue ? (p.isDark ? .hex(0xFFBF85) : .hex(0x8A400E)) : p.primaryText
        borderColor = p.border
        useOutline(p, darkRadius: 5, paperWidth: 1)
        toolTip = date.map { $0.formatted(date: .abbreviated, time: .shortened) + tr(" · 修改或清除提醒", " · Edit or clear reminder") } ?? tr("设置计划完成时间", "Set task due time")
        setAccessibilityLabel(toolTip)
    }
}

private final class TodoRowView: FlippedView {
    let item: TodoItem
    var onToggle: (() -> Void)?
    var onFocus: (() -> Void)?
    var onSetTime: ((NSView) -> Void)?
    private let timeButton = StyledPillButton()
    var onDelete: (() -> Void)?

    private var theme: AppTheme = .darkNotch
    private(set) var strikeProgress: CGFloat = 0
    private var isAnimatingStrike = false
    private var hovered = false { didSet { updateHoverControls(); needsDisplay = true } }
    private var tracking: NSTrackingArea?

    private let focusButton = StyledPillButton()
    private let deleteButton = StyledPillButton()

    init(item: TodoItem) {
        self.item = item
        super.init(frame: .zero)

        timeButton.onClick = { [weak self] in
            guard let self else { return }
            self.onSetTime?(self.timeButton)
        }
        addSubview(timeButton)
        focusButton.iconKind = .clock
        focusButton.titleText = tr("专注", "Focus")
        focusButton.font = .systemFont(ofSize: 9.2, weight: .semibold)
        focusButton.cornerRadius = 5
        focusButton.isHidden = true
        focusButton.onClick = { [weak self] in self?.onFocus?() }
        addSubview(focusButton)

        deleteButton.iconKind = .close
        deleteButton.cornerRadius = 5
        deleteButton.isHidden = true
        deleteButton.onClick = { [weak self] in self?.onDelete?() }
        addSubview(deleteButton)
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func update(item: TodoItem, theme: AppTheme, strikeProgress: CGFloat, isAnimatingStrike: Bool) {
        self.theme = theme
        self.strikeProgress = strikeProgress
        self.isAnimatingStrike = isAnimatingStrike
        let p = theme.palette
        refreshTime()
        focusButton.bgColor = p.focusAccentSoft
        focusButton.borderColor = p.focusAccentBorder
        focusButton.textColor = p.isDark ? p.focusAccent : p.primaryText
        focusButton.useOutline(p, darkRadius: 5, paperWidth: 1)

        deleteButton.bgColor = p.cardHoverBG
        deleteButton.borderColor = p.border
        deleteButton.textColor = p.secondaryText
        deleteButton.useOutline(p, darkRadius: 5, paperWidth: 1)
        updateHoverControls()
        needsDisplay = true
    }

    func refreshTime() {
        timeButton.styleDueDate(item.dueAt, theme: theme)
    }

    func updateStrikeProgress(_ progress: CGFloat, isAnimating: Bool) {
        self.strikeProgress = progress
        self.isAnimatingStrike = isAnimating
        needsDisplay = true
    }

    private var titleWidth: CGFloat {
        let edge = [focusButton, deleteButton, timeButton].first { !$0.isHidden }?.frame.minX
        return max(20, (edge.map { $0 - 4 } ?? (bounds.width - 10)) - 29)
    }

    func strikethroughLinePoints() -> (start: CGPoint, end: CGPoint) {
        let textX: CGFloat = 29
        let maxTextW = titleWidth
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11.2, weight: .regular)]
        let measured = min(maxTextW, (item.title as NSString).size(withAttributes: attrs).width)
        let midY = bounds.midY
        return (CGPoint(x: textX, y: midY), CGPoint(x: textX + measured, y: midY))
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard tracking == nil else { return } // .inVisibleRect follows resizing and scrolling.
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if !timeButton.isHidden && timeButton.frame.contains(pt) { return }
        if !focusButton.isHidden && focusButton.frame.contains(pt) { return }
        if !deleteButton.isHidden && deleteButton.frame.contains(pt) { return }
        onToggle?()
    }

    override func layout() {
        super.layout()
        // Keep the time label stationary while the other hover actions appear to its left.
        let w: CGFloat = item.dueAt == nil ? 22 : 55
        timeButton.frame = CGRect(x: bounds.width - w - 5, y: (bounds.height - 18) / 2, width: w, height: 18)
        let right = item.isCompleted ? bounds.width - 5 : timeButton.frame.minX - 4
        deleteButton.frame = CGRect(x: right - 18, y: (bounds.height - 18) / 2, width: 18, height: 18)
        focusButton.frame = CGRect(x: deleteButton.frame.minX - 45, y: (bounds.height - 18) / 2, width: 41, height: 18)
    }

    private func updateHoverControls() {
        timeButton.isHidden = item.isCompleted || (!hovered && item.dueAt == nil)
        focusButton.isHidden = !hovered || item.isCompleted
        deleteButton.isHidden = !hovered
    }

    override func draw(_ dirtyRect: NSRect) {
        let p = theme.palette
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 7.5, yRadius: 7.5)

        if !p.isDark {
            (isAnimatingStrike ? p.focusAccentSoft : (hovered ? p.cardHoverBG : p.cardBG)).setFill()
            bounds.fill()
            p.divider.setFill()
            CGRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()
        } else if isAnimatingStrike {
            p.focusAccentSoft.setFill()
            path.fill()
            p.focusAccentBorder.setStroke()
        } else if hovered {
            p.cardHoverBG.setFill()
            path.fill()
            p.border.setStroke()
        } else {
            NSColor.white.withAlphaComponent(0.028).setFill()
            path.fill()
            NSColor.white.withAlphaComponent(0.04).setStroke()
        }
        if p.isDark {
            path.lineWidth = 1
            path.stroke()
        }

        // Checkbox
        let chkRect = CGRect(x: 8, y: (bounds.height - 14) / 2, width: 14, height: 14)
        let checkRadius: CGFloat = p.isDark ? 4 : 0
        let chkPath = NSBezierPath(roundedRect: chkRect, xRadius: checkRadius, yRadius: checkRadius)
        if item.isCompleted {
            (isAnimatingStrike ? p.focusAccent : p.todoAccent).setFill()
            chkPath.fill()
            if !p.isDark {
                p.border.setStroke()
                chkPath.lineWidth = 1.5
                chkPath.stroke()
            }
            if let cg = NSGraphicsContext.current?.cgContext {
                cg.saveGState()
                cg.setStrokeColor(p.checkMarkColor.cgColor)
                cg.setLineWidth(1.8)
                cg.setLineCap(.round)
                cg.setLineJoin(.round)
                cg.move(to: CGPoint(x: chkRect.minX + 3.2, y: chkRect.midY + 0.2))
                cg.addLine(to: CGPoint(x: chkRect.minX + 5.8, y: chkRect.maxY - 3.3))
                cg.addLine(to: CGPoint(x: chkRect.maxX - 3.0, y: chkRect.minY + 3.8))
                cg.strokePath()
                cg.restoreGState()
            }
        } else {
            (p.isDark ? NSColor.clear : p.inputBG).setFill()
            chkPath.fill()
            (p.isDark ? NSColor.hex(0x5E584E) : p.border).setStroke()
            chkPath.lineWidth = 1.3
            chkPath.stroke()
        }

        // Task text
        let textX: CGFloat = 29
        let textW = titleWidth
        let textColor: NSColor
        if item.isCompleted {
            textColor = isAnimatingStrike ? p.secondaryText : p.mutedText
        } else {
            textColor = p.primaryText
        }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11.2, weight: .regular),
            .foregroundColor: textColor,
            .paragraphStyle: style
        ]
        let textRect = CGRect(x: textX, y: (bounds.height - 15) / 2, width: textW, height: 15)
        (item.title as NSString).draw(in: textRect, withAttributes: attrs)

        // Progressive left-to-right strikethrough
        if strikeProgress > 0.001 {
            let measured = min(textW, (item.title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11.2)]).width)
            let lineW = measured * strikeProgress
            let lineY = bounds.midY
            let strikeColor = isAnimatingStrike ? p.focusAccent : p.mutedText.withAlphaComponent(0.75)
            strikeColor.setStroke()
            let line = NSBezierPath()
            line.move(to: CGPoint(x: textX, y: lineY))
            line.line(to: CGPoint(x: textX + lineW, y: lineY))
            line.lineWidth = isAnimatingStrike ? 1.7 : 1.15
            line.lineCapStyle = .round
            line.stroke()
        }
    }
}

private final class CalendarEventRowView: FlippedView {
    let event: CalendarEventItem
    var onAddToToday: (() -> Void)?
    var onOpenInCalendar: (() -> Void)?

    private var theme: AppTheme = .darkNotch
    private var badge: (text: String, style: CalendarEventItem.DayStyle) = ("", .later)
    private var timeLabel = ""
    private var hovered = false {
        didSet {
            guard oldValue != hovered else { return }
            addTodayButton.alphaValue = hovered ? 1 : 0
            needsDisplay = true
        }
    }
    private var tracking: NSTrackingArea?
    private let addTodayButton = StyledPillButton()

    init(event: CalendarEventItem) {
        self.event = event
        super.init(frame: .zero)
        addTodayButton.titleText = tr("+ 今日", "+ Today")
        addTodayButton.font = .systemFont(ofSize: 8.8, weight: .semibold)
        addTodayButton.cornerRadius = 5
        addTodayButton.alphaValue = 0
        addTodayButton.onClick = { [weak self] in self?.onAddToToday?() }
        addSubview(addTodayButton)
    }

    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func update(theme: AppTheme) {
        self.theme = theme
        badge = event.relativeDayBadge
        timeLabel = event.timeText
        let p = theme.palette
        addTodayButton.bgColor = p.todoAccentSoft
        addTodayButton.borderColor = p.todoAccentBorder
        addTodayButton.textColor = p.isDark ? .hex(0xA6D9C7) : p.primaryText
        addTodayButton.useOutline(p, darkRadius: 5, paperWidth: 1)
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard tracking == nil else { return } // .inVisibleRect follows resizing and scrolling.
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if hovered && addTodayButton.frame.contains(pt) { return }
        onOpenInCalendar?()
    }

    override func layout() {
        super.layout()
        addTodayButton.frame = CGRect(x: bounds.width - 42, y: 6, width: 36, height: 16)
    }

    override func draw(_ dirtyRect: NSRect) {
        let p = theme.palette
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 8.5, yRadius: 8.5)
        (hovered ? p.cardHoverBG : p.cardBG).setFill()
        if p.isDark {
            path.fill()
            p.border.setStroke()
            path.lineWidth = 1
            path.stroke()
        } else {
            bounds.fill()
            p.divider.setFill()
            CGRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()
        }

        // Left calendar color bar
        event.calendarColor.setFill()
        if p.isDark {
            NSBezierPath(roundedRect: CGRect(x: 1, y: 6, width: 3, height: bounds.height - 12), xRadius: 1.5, yRadius: 1.5).fill()
        } else {
            NSBezierPath(ovalIn: CGRect(x: 5, y: 13, width: 4, height: 4)).fill()
        }

        // Event title
        let titleRightPad: CGFloat = 46
        let contentX: CGFloat = p.isDark ? 10 : 14
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: p.primaryText,
            .paragraphStyle: style
        ]
        (event.title as NSString).draw(in: CGRect(x: contentX, y: 6,
                                                   width: max(20, bounds.width - contentX - titleRightPad), height: 15),
                                       withAttributes: titleAttrs)

        // Relative day chip + time
        let chipBG: NSColor
        let chipFG: NSColor
        switch badge.style {
        case .today:
            chipBG = p.isDark ? .hex(0x5B9CF6, alpha: 0.18) : .hex(0xF9E8A8)
            chipFG = p.isDark ? .hex(0x8BBAF9) : p.primaryText
        case .tomorrow:
            chipBG = p.isDark ? .hex(0xF08A5D, alpha: 0.18) : p.todoAccentSoft
            chipFG = p.isDark ? .hex(0xF3AA86) : p.primaryText
        case .later:
            chipBG = p.todoAccentSoft
            chipFG = p.isDark ? .hex(0x9BD0BE) : p.primaryText
        }
        let chipAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 8.8, weight: .bold),
            .foregroundColor: chipFG
        ]
        let chipSize = (badge.text as NSString).size(withAttributes: chipAttrs)
        let chipW = chipSize.width + 8
        let chipX = p.isDark ? 10 : bounds.maxX - chipW - 7
        let chipY: CGFloat = p.isDark ? 23.5 : 25
        let chipRect = CGRect(x: chipX, y: chipY, width: chipW, height: 13.5)
        chipBG.setFill()
        let chipRadius: CGFloat = p.isDark ? 3.5 : 0
        NSBezierPath(roundedRect: chipRect, xRadius: chipRadius, yRadius: chipRadius).fill()
        (badge.text as NSString).draw(at: CGPoint(x: chipRect.minX + 4, y: chipRect.minY + 1), withAttributes: chipAttrs)

        let timeAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .regular),
            .foregroundColor: p.secondaryText
        ]
        (timeLabel as NSString).draw(at: CGPoint(x: p.isDark ? chipRect.maxX + 5 : contentX, y: 24),
                                         withAttributes: timeAttrs)
    }
}
