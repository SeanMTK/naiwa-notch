import AppKit

/// Floating borderless child panel for Date (Y/M/D) and Time-Range pickers, themed to match AppTheme.
@MainActor
final class FloatingPickerController {
    private var panel: NSPanel?
    var onFrameChanged: ((CGRect?) -> Void)?

    var currentScreenFrame: CGRect? {
        guard let panel, panel.isVisible else { return nil }
        return panel.frame
    }

    var isVisible: Bool { panel?.isVisible == true }

    func show(content: NSView, size: CGSize, anchoredTo anchorView: NSView) {
        dismiss()
        guard let anchorWindow = anchorView.window else { return }
        let rectInWindow = anchorView.convert(anchorView.bounds, to: nil)
        let anchorScreen = anchorWindow.convertToScreen(rectInWindow)

        var originX = anchorScreen.midX - size.width / 2
        var originY = anchorScreen.minY - size.height - 6

        if let screen = anchorWindow.screen ?? NSScreen.main {
            let vf = screen.visibleFrame
            originX = max(vf.minX + 8, min(vf.maxX - size.width - 8, originX))
            if originY < vf.minY + 8 {
                originY = anchorScreen.maxY + 6
            }
        }

        let frame = CGRect(origin: CGPoint(x: originX, y: originY), size: size)
        let popup = FloatingPopupPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                       backing: .buffered, defer: false)
        popup.isOpaque = false
        popup.backgroundColor = .clear
        popup.hasShadow = true
        popup.hidesOnDeactivate = false
        popup.animationBehavior = .none
        popup.level = NSWindow.Level(rawValue: anchorWindow.level.rawValue + 1)
        popup.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        content.frame = CGRect(origin: .zero, size: size)
        popup.contentView = content
        popup.orderFrontRegardless()
        self.panel = popup
        onFrameChanged?(frame)
    }

    func dismiss() {
        guard let panel else { return }
        panel.orderOut(nil)
        self.panel = nil
        onFrameChanged?(nil)
    }
}

private final class FloatingPopupPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Interactive Year / Month / Day graphical calendar popup.
final class DateCalendarPickerView: FlippedView {
    var onSelectDate: ((Date) -> Void)?
    var onDismiss: (() -> Void)?

    private let theme: AppTheme
    private var selectedDate: Date
    private var displayYear: Int
    private var displayMonth: Int

    private let prevYearBtn = StyledPillButton()
    private let nextYearBtn = StyledPillButton()
    private let prevMonthBtn = StyledPillButton()
    private let nextMonthBtn = StyledPillButton()
    private let todayBtn = StyledPillButton()
    private var dayButtons: [DayCellButton] = []

    init(selectedDate: Date, theme: AppTheme) {
        self.selectedDate = selectedDate
        self.theme = theme
        let comps = Calendar.current.dateComponents([.year, .month], from: selectedDate)
        self.displayYear = comps.year ?? 2026
        self.displayMonth = comps.month ?? 12
        super.init(frame: CGRect(x: 0, y: 0, width: 244, height: 242))

        setupHeaderControls()
        rebuildGrid()
    }

    required init?(coder: NSCoder) { nil }

    private func setupHeaderControls() {
        let p = theme.palette
        for (btn, title) in [(prevYearBtn, "«"), (nextYearBtn, "»"), (prevMonthBtn, "‹"), (nextMonthBtn, "›")] {
            btn.titleText = title
            btn.font = .systemFont(ofSize: 12, weight: .bold)
            btn.cornerRadius = 6
            btn.bgColor = p.cardBG
            btn.borderColor = p.border
            btn.textColor = p.primaryText
            addSubview(btn)
        }
        prevYearBtn.onClick = { [weak self] in self?.shiftYear(-1) }
        nextYearBtn.onClick = { [weak self] in self?.shiftYear(1) }
        prevMonthBtn.onClick = { [weak self] in self?.shiftMonth(-1) }
        nextMonthBtn.onClick = { [weak self] in self?.shiftMonth(1) }

        todayBtn.titleText = tr("今天", "Today")
        todayBtn.font = .systemFont(ofSize: 9.8, weight: .semibold)
        todayBtn.cornerRadius = 6
        todayBtn.bgColor = p.todoAccentSoft
        todayBtn.borderColor = p.todoAccentBorder
        todayBtn.textColor = p.isDark ? .hex(0xA4D8C6) : .hex(0x2D5B4B)
        todayBtn.onClick = { [weak self] in
            let now = Date()
            self?.onSelectDate?(now)
        }
        addSubview(todayBtn)
    }

    private func shiftYear(_ delta: Int) {
        displayYear = max(2020, min(2099, displayYear + delta))
        rebuildGrid()
        needsDisplay = true
    }

    private func shiftMonth(_ delta: Int) {
        var m = displayMonth + delta
        var y = displayYear
        if m < 1 { m = 12; y -= 1 }
        if m > 12 { m = 1; y += 1 }
        displayYear = max(2020, min(2099, y))
        displayMonth = m
        rebuildGrid()
        needsDisplay = true
    }

    private func rebuildGrid() {
        dayButtons.forEach { $0.removeFromSuperview() }
        dayButtons.removeAll()

        let cal = Calendar.current
        var firstComps = DateComponents()
        firstComps.year = displayYear
        firstComps.month = displayMonth
        firstComps.day = 1
        guard let firstDay = cal.date(from: firstComps),
              let range = cal.range(of: .day, in: .month, for: firstDay) else { return }

        // Convert Sunday=1...Saturday=7 to Monday=0...Sunday=6
        let weekday = cal.component(.weekday, from: firstDay)
        let leadingBlanks = (weekday + 5) % 7
        let totalDays = range.count
        let today = Date()

        for day in 1...totalDays {
            var c = firstComps
            c.day = day
            guard let date = cal.date(from: c) else { continue }
            let slot = leadingBlanks + (day - 1)
            let col = slot % 7
            let row = slot / 7
            let cell = DayCellButton(
                day: day,
                isToday: cal.isDate(date, inSameDayAs: today),
                isSelected: cal.isDate(date, inSameDayAs: selectedDate),
                theme: theme
            )
            let cellW: CGFloat = 30
            let cellH: CGFloat = 25
            let startX: CGFloat = 14
            let startY: CGFloat = 78
            cell.frame = CGRect(x: startX + CGFloat(col) * (cellW + 1),
                                y: startY + CGFloat(row) * (cellH + 1),
                                width: cellW, height: cellH)
            cell.onClick = { [weak self] in
                self?.onSelectDate?(date)
            }
            dayButtons.append(cell)
            addSubview(cell)
        }
    }

    override func layout() {
        super.layout()
        // Row 1: Year & Month steppers + Today
        prevYearBtn.frame = CGRect(x: 12, y: 12, width: 22, height: 22)
        nextYearBtn.frame = CGRect(x: 82, y: 12, width: 22, height: 22)

        prevMonthBtn.frame = CGRect(x: 112, y: 12, width: 22, height: 22)
        nextMonthBtn.frame = CGRect(x: 168, y: 12, width: 22, height: 22)

        todayBtn.frame = CGRect(x: bounds.width - 46, y: 12, width: 34, height: 22)
    }

    override func draw(_ dirtyRect: NSRect) {
        let p = theme.palette
        let rect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let path = NSBezierPath(roundedRect: rect, xRadius: 13, yRadius: 13)
        p.canvasBG.setFill()
        path.fill()
        p.border.setStroke()
        path.lineWidth = 1.2
        path.stroke()

        // Year & Month labels
        let headAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .bold),
            .foregroundColor: p.primaryText
        ]
        let yearStr = tr("\(displayYear)年", "\(displayYear)") as NSString
        let ys = yearStr.size(withAttributes: headAttrs)
        yearStr.draw(at: CGPoint(x: 34 + (48 - ys.width) / 2, y: 15.5), withAttributes: headAttrs)

        let monthFormatter = DateFormatter()
        monthFormatter.locale = AppLanguage.current.locale
        let monthStr = tr("\(displayMonth)月", monthFormatter.shortMonthSymbols[displayMonth - 1]) as NSString
        let ms = monthStr.size(withAttributes: headAttrs)
        monthStr.draw(at: CGPoint(x: 134 + (34 - ms.width) / 2, y: 15.5), withAttributes: headAttrs)

        // Subtle divider
        p.divider.setFill()
        CGRect(x: 12, y: 42, width: bounds.width - 24, height: 1).fill()

        // Weekday headers
        let wkAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9.8, weight: .semibold),
            .foregroundColor: p.mutedText
        ]
        let names = [tr("一", "Mon"), tr("二", "Tue"), tr("三", "Wed"), tr("四", "Thu"), tr("五", "Fri"), tr("六", "Sat"), tr("日", "Sun")]
        for (i, n) in names.enumerated() {
            let s = (n as NSString).size(withAttributes: wkAttrs)
            let x = 14 + CGFloat(i) * 31 + (30 - s.width) / 2
            (n as NSString).draw(at: CGPoint(x: x, y: 54), withAttributes: wkAttrs)
        }
    }
}

private final class DayCellButton: NSControl {
    let day: Int
    let isToday: Bool
    let isSelected: Bool
    let theme: AppTheme
    var onClick: (() -> Void)?

    private var hovered = false { didSet { needsDisplay = true } }
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(day: Int, isToday: Bool, isSelected: Bool, theme: AppTheme) {
        self.day = day
        self.isToday = isToday
        self.isSelected = isSelected
        self.theme = theme
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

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
    override func mouseDown(with event: NSEvent) { onClick?() }

    override func draw(_ dirtyRect: NSRect) {
        let p = theme.palette
        let rect = bounds.insetBy(dx: 2, dy: 1.5)
        let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)

        if isSelected {
            p.todoAccent.setFill()
            path.fill()
        } else if hovered {
            p.cardHoverBG.setFill()
            path.fill()
        }

        if isToday && !isSelected {
            p.focusAccent.setStroke()
            path.lineWidth = 1.2
            path.stroke()
        }

        let color: NSColor
        if isSelected {
            color = p.checkMarkColor
        } else if isToday {
            color = p.isDark ? p.focusAccent : .hex(0x9A6E10)
        } else {
            color = p.primaryText
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10.8, weight: (isSelected || isToday) ? .bold : .regular),
            .foregroundColor: color
        ]
        let str = "\(day)" as NSString
        let size = str.size(withAttributes: attrs)
        str.draw(at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2 - 0.5),
                 withAttributes: attrs)
    }
}

/// Interactive Start-Time & End-Time Range Picker popup with independent hour/minute controls & quick durations.
final class TimeRangePickerView: FlippedView {
    var onRangeChanged: ((Int, Int) -> Void)?
    var onDone: (() -> Void)?

    private let theme: AppTheme
    private var startMinutes: Int
    private var endMinutes: Int

    private let startHourUp = StyledPillButton()
    private let startHourDown = StyledPillButton()
    private let startMinUp = StyledPillButton()
    private let startMinDown = StyledPillButton()

    private let endHourUp = StyledPillButton()
    private let endHourDown = StyledPillButton()
    private let endMinUp = StyledPillButton()
    private let endMinDown = StyledPillButton()

    private var durationButtons: [(StyledPillButton, Int)] = []
    private let doneButton = StyledPillButton()

    init(startMinutes: Int, endMinutes: Int, theme: AppTheme) {
        self.startMinutes = max(0, min(23 * 60 + 50, startMinutes))
        self.endMinutes = max(self.startMinutes + 5, min(23 * 60 + 55, endMinutes))
        self.theme = theme
        super.init(frame: CGRect(x: 0, y: 0, width: 252, height: 186))
        setupControls()
    }

    required init?(coder: NSCoder) { nil }

    private func setupControls() {
        let p = theme.palette
        let steppers: [(StyledPillButton, String, () -> Void)] = [
            (startHourUp, "▲", { [weak self] in self?.adjustStart(delta: 60) }),
            (startHourDown, "▼", { [weak self] in self?.adjustStart(delta: -60) }),
            (startMinUp, "▲", { [weak self] in self?.adjustStart(delta: 5) }),
            (startMinDown, "▼", { [weak self] in self?.adjustStart(delta: -5) }),
            (endHourUp, "▲", { [weak self] in self?.adjustEnd(delta: 60) }),
            (endHourDown, "▼", { [weak self] in self?.adjustEnd(delta: -60) }),
            (endMinUp, "▲", { [weak self] in self?.adjustEnd(delta: 5) }),
            (endMinDown, "▼", { [weak self] in self?.adjustEnd(delta: -5) })
        ]
        for (btn, title, action) in steppers {
            btn.titleText = title
            btn.font = .systemFont(ofSize: 8.5, weight: .bold)
            btn.cornerRadius = 5
            btn.bgColor = p.cardBG
            btn.borderColor = p.border
            btn.textColor = p.secondaryText
            btn.onClick = action
            addSubview(btn)
        }

        for (label, mins) in [("30m", 30), ("1h", 60), ("1.5h", 90), ("2h", 120)] {
            let btn = StyledPillButton()
            btn.titleText = label
            btn.font = .systemFont(ofSize: 9.8, weight: .semibold)
            btn.cornerRadius = 6
            btn.onClick = { [weak self] in self?.applyDuration(mins) }
            durationButtons.append((btn, mins))
            addSubview(btn)
        }

        doneButton.titleText = tr("确定", "Done")
        doneButton.font = .systemFont(ofSize: 10.5, weight: .bold)
        doneButton.cornerRadius = 7
        doneButton.bgColor = p.todoAccent
        doneButton.borderColor = p.todoAccent
        doneButton.textColor = p.checkMarkColor
        doneButton.onClick = { [weak self] in self?.onDone?() }
        addSubview(doneButton)

        refreshStyles()
    }

    private func adjustStart(delta: Int) {
        let oldDuration = max(5, endMinutes - startMinutes)
        let newStart = max(0, min(23 * 60 + 50, startMinutes + delta))
        startMinutes = newStart
        if endMinutes <= startMinutes {
            endMinutes = min(23 * 60 + 55, startMinutes + oldDuration)
        }
        notify()
    }

    private func adjustEnd(delta: Int) {
        let candidate = endMinutes + delta
        endMinutes = max(startMinutes + 5, min(23 * 60 + 55, candidate))
        notify()
    }

    private func applyDuration(_ mins: Int) {
        endMinutes = min(23 * 60 + 55, startMinutes + mins)
        if endMinutes <= startMinutes {
            startMinutes = max(0, endMinutes - mins)
        }
        notify()
    }

    private func notify() {
        refreshStyles()
        needsDisplay = true
        onRangeChanged?(startMinutes, endMinutes)
    }

    private func refreshStyles() {
        let p = theme.palette
        let dur = endMinutes - startMinutes
        for (btn, mins) in durationButtons {
            let active = dur == mins
            btn.bgColor = active ? p.todoAccentSoft : p.cardBG
            btn.borderColor = active ? p.todoAccentBorder : p.border
            btn.textColor = active ? (p.isDark ? .hex(0xA4D8C6) : .hex(0x2D5B4B)) : p.secondaryText
        }
    }

    override func layout() {
        super.layout()
        // Left group: Start (x: 14..116), Right group: End (x: 136..238)
        let upY: CGFloat = 30
        let downY: CGFloat = 78
        let btnW: CGFloat = 38
        let btnH: CGFloat = 17

        startHourUp.frame = CGRect(x: 18, y: upY, width: btnW, height: btnH)
        startHourDown.frame = CGRect(x: 18, y: downY, width: btnW, height: btnH)
        startMinUp.frame = CGRect(x: 68, y: upY, width: btnW, height: btnH)
        startMinDown.frame = CGRect(x: 68, y: downY, width: btnW, height: btnH)

        endHourUp.frame = CGRect(x: 146, y: upY, width: btnW, height: btnH)
        endHourDown.frame = CGRect(x: 146, y: downY, width: btnW, height: btnH)
        endMinUp.frame = CGRect(x: 196, y: upY, width: btnW, height: btnH)
        endMinDown.frame = CGRect(x: 196, y: downY, width: btnW, height: btnH)

        let durY: CGFloat = 112
        let durGap: CGFloat = 6
        let durW = floor((bounds.width - 28 - durGap * 3) / 4)
        for (i, pair) in durationButtons.enumerated() {
            pair.0.frame = CGRect(x: 14 + CGFloat(i) * (durW + durGap), y: durY, width: durW, height: 22)
        }

        doneButton.frame = CGRect(x: bounds.width - 68, y: bounds.height - 34, width: 54, height: 24)
    }

    override func draw(_ dirtyRect: NSRect) {
        let p = theme.palette
        let rect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let path = NSBezierPath(roundedRect: rect, xRadius: 13, yRadius: 13)
        p.canvasBG.setFill()
        path.fill()
        p.border.setStroke()
        path.lineWidth = 1.2
        path.stroke()

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10.5, weight: .semibold),
            .foregroundColor: p.secondaryText
        ]
        (tr("开始时间", "Start") as NSString).draw(at: CGPoint(x: 42, y: 11), withAttributes: titleAttrs)
        (tr("结束时间", "End") as NSString).draw(at: CGPoint(x: 170, y: 11), withAttributes: titleAttrs)

        let numAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 17, weight: .bold),
            .foregroundColor: p.primaryText
        ]
        let colonAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 15, weight: .bold),
            .foregroundColor: p.mutedText
        ]

        func drawNum(_ val: Int, inBox x: CGFloat) {
            let box = CGRect(x: x, y: 50, width: 38, height: 25)
            p.inputBG.setFill()
            NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()
            p.border.setStroke()
            let bp = NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6)
            bp.lineWidth = 1
            bp.stroke()
            let str = String(format: "%02d", val) as NSString
            let s = str.size(withAttributes: numAttrs)
            str.draw(at: CGPoint(x: box.midX - s.width / 2, y: box.midY - s.height / 2 - 0.5), withAttributes: numAttrs)
        }

        drawNum(startMinutes / 60, inBox: 18)
        drawNum(startMinutes % 60, inBox: 68)
        (":" as NSString).draw(at: CGPoint(x: 59.5, y: 52.5), withAttributes: colonAttrs)

        ("–" as NSString).draw(at: CGPoint(x: 121.5, y: 53), withAttributes: colonAttrs)

        drawNum(endMinutes / 60, inBox: 146)
        drawNum(endMinutes % 60, inBox: 196)
        (":" as NSString).draw(at: CGPoint(x: 187.5, y: 52.5), withAttributes: colonAttrs)

        // Duration summary on bottom left
        let dur = max(5, endMinutes - startMinutes)
        let h = dur / 60
        let m = dur % 60
        let summary: String
        if h > 0 && m > 0 { summary = tr("时长：\(h) 小时 \(m) 分", "Duration: \(h) hr \(m) min") }
        else if h > 0 { summary = tr("时长：\(h) 小时", "Duration: \(h) hr") }
        else { summary = tr("时长：\(m) 分钟", "Duration: \(m) min") }
        let sumAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10.2, weight: .medium),
            .foregroundColor: p.secondaryText
        ]
        (summary as NSString).draw(at: CGPoint(x: 14, y: bounds.height - 29), withAttributes: sumAttrs)
    }
}
