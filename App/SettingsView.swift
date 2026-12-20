import AppKit

final class SettingsView: FlippedView {
    var onThemeSelected: ((AppTheme) -> Void)?
    var onToggleOvertimeFlow: ((Bool) -> Void)?
    var onTogglePin: ((Bool) -> Void)?
    var onSelectCalendarAction: (() -> Void)?

    private var theme: AppTheme = .darkNotch
    private var allowOvertimeFlow = false
    private var pinned = false
    private var calendarAuth: CalendarAuthState = .notDetermined
    private var selectedCalendar: WritableCalendarOption?
    private var calendarCount = 0

    private let darkCard = ThemeSwatchCard(option: .darkNotch)
    private let roomCard = ThemeSwatchCard(option: .cozyRoom)
    private let calendarButton = StyledPillButton()
    private let overtimeSwitch = CompactToggleSwitch()
    private let pinSwitch = CompactToggleSwitch()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        darkCard.onClick = { [weak self] in self?.onThemeSelected?(.darkNotch) }
        roomCard.onClick = { [weak self] in self?.onThemeSelected?(.cozyRoom) }
        addSubview(darkCard)
        addSubview(roomCard)

        calendarButton.font = .systemFont(ofSize: 10.5, weight: .semibold)
        calendarButton.cornerRadius = 6
        calendarButton.onClick = { [weak self] in self?.onSelectCalendarAction?() }
        addSubview(calendarButton)

        overtimeSwitch.onToggle = { [weak self] value in self?.onToggleOvertimeFlow?(value) }
        addSubview(overtimeSwitch)

        pinSwitch.onToggle = { [weak self] value in self?.onTogglePin?(value) }
        addSubview(pinSwitch)
    }

    required init?(coder: NSCoder) { nil }

    func update(theme: AppTheme, allowOvertimeFlow: Bool, pinned: Bool,
                calendarAuth: CalendarAuthState, selectedCalendar: WritableCalendarOption?,
                calendarCount: Int) {
        self.theme = theme
        self.allowOvertimeFlow = allowOvertimeFlow
        self.pinned = pinned
        self.calendarAuth = calendarAuth
        self.selectedCalendar = selectedCalendar
        self.calendarCount = calendarCount

        let p = theme.palette
        darkCard.update(selected: theme == .darkNotch, palette: p)
        roomCard.update(selected: theme == .cozyRoom, palette: p)

        overtimeSwitch.isOn = allowOvertimeFlow
        overtimeSwitch.onColor = p.focusAccent
        overtimeSwitch.offColor = p.isDark ? .hex(0x34312B) : .hex(0xD8CEBC)
        overtimeSwitch.knobOnColor = p.focusButtonText
        overtimeSwitch.knobOffColor = p.secondaryText

        pinSwitch.isOn = pinned
        pinSwitch.onColor = p.todoAccent
        pinSwitch.offColor = p.isDark ? .hex(0x34312B) : .hex(0xD8CEBC)
        pinSwitch.knobOnColor = p.checkMarkColor
        pinSwitch.knobOffColor = p.secondaryText

        calendarButton.bgColor = p.isDark ? .hex(0x2B2823) : .hex(0xFFFDF8)
        calendarButton.borderColor = p.border
        calendarButton.textColor = p.primaryText
        switch calendarAuth {
        case .authorized:
            if let cal = selectedCalendar {
                let suffix = calendarCount > 1 ? " ▾" : ""
                calendarButton.titleText = "\(cal.title)\(suffix)"
                calendarButton.dotColor = cal.color
            } else {
                calendarButton.titleText = "无可用日历"
                calendarButton.dotColor = nil
            }
        case .notDetermined:
            calendarButton.titleText = "授权连接"
            calendarButton.dotColor = nil
        case .denied:
            calendarButton.titleText = "前往开启"
            calendarButton.dotColor = nil
        }

        needsLayout = true
        needsDisplay = true
    }

    private var leftRect: CGRect {
        let padX: CGFloat = 18
        let gap: CGFloat = 14
        let leftW = floor((bounds.width - padX * 2 - gap) * 0.49)
        return CGRect(x: padX, y: 10, width: leftW, height: bounds.height - 20)
    }

    private var rightRect: CGRect {
        let l = leftRect
        let padX: CGFloat = 18
        let gap: CGFloat = 14
        return CGRect(x: l.maxX + gap, y: 10, width: max(0, bounds.width - l.maxX - gap - padX), height: bounds.height - 20)
    }

    override func layout() {
        super.layout()
        let l = leftRect
        let cardGap: CGFloat = 8
        let cardW = floor((l.width - cardGap) / 2)
        let cardH = min(92, max(76, l.height - 54))
        darkCard.frame = CGRect(x: l.minX, y: l.minY + 20, width: cardW, height: cardH)
        roomCard.frame = CGRect(x: l.minX + cardW + cardGap, y: l.minY + 20, width: cardW, height: cardH)

        let r = rightRect
        let rowH: CGFloat = 38
        let rowGap: CGFloat = 7
        let row0Y = r.minY + 20
        let row1Y = row0Y + rowH + rowGap
        let row2Y = row1Y + rowH + rowGap

        let calBtnW = min(96, max(74, r.width * 0.40))
        calendarButton.frame = CGRect(x: r.maxX - calBtnW - 9, y: row0Y + (rowH - 22) / 2, width: calBtnW, height: 22)
        overtimeSwitch.frame = CGRect(x: r.maxX - 38, y: row1Y + (rowH - 18) / 2, width: 28, height: 18)
        pinSwitch.frame = CGRect(x: r.maxX - 38, y: row2Y + (rowH - 18) / 2, width: 28, height: 18)
    }

    override func draw(_ dirtyRect: NSRect) {
        let p = theme.palette
        p.canvasBG.setFill()
        bounds.fill()

        let l = leftRect
        let r = rightRect

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: p.secondaryText
        ]
        ("外观主题" as NSString).draw(at: CGPoint(x: l.minX + 2, y: l.minY + 1), withAttributes: titleAttrs)
        ("专注与日历设置" as NSString).draw(at: CGPoint(x: r.minX + 2, y: r.minY + 1), withAttributes: titleAttrs)

        let tipAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10, weight: .regular),
            .foregroundColor: p.mutedText
        ]
        let tipY = darkCard.frame.maxY + 8
        let tipRect = CGRect(x: l.minX + 2, y: tipY, width: l.width - 4, height: max(0, l.maxY - tipY))
        ("切换后专注页、待办页与设置页即时生效，偏好自动保存在本地。" as NSString).draw(in: tipRect, withAttributes: tipAttrs)

        let rows: [(String, String)] = [
            ("默认写入日历", "新建日程同步至此账户"),
            ("到点进入心流正计时", "不强制打断，手动结束"),
            ("移开鼠标保持展开", "等同菜单栏固定选项")
        ]
        let rowH: CGFloat = 38
        let rowGap: CGFloat = 7
        for (idx, row) in rows.enumerated() {
            let y = r.minY + 20 + CGFloat(idx) * (rowH + rowGap)
            let box = CGRect(x: r.minX, y: y, width: r.width, height: rowH)
            let path = NSBezierPath(roundedRect: box, xRadius: 9, yRadius: 9)
            p.cardBG.setFill()
            path.fill()
            p.border.setStroke()
            path.lineWidth = 1
            path.stroke()

            let mainAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11.2, weight: .medium),
                .foregroundColor: p.primaryText
            ]
            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 9.5, weight: .regular),
                .foregroundColor: p.mutedText
            ]
            (row.0 as NSString).draw(at: CGPoint(x: box.minX + 10, y: box.minY + 5.5), withAttributes: mainAttrs)
            (row.1 as NSString).draw(at: CGPoint(x: box.minX + 10, y: box.minY + 20.5), withAttributes: subAttrs)
        }
    }
}

private final class ThemeSwatchCard: NSControl {
    let option: AppTheme
    var onClick: (() -> Void)?

    private var selected = false
    private var palette = ThemePalette.darkNotch
    private var hovered = false { didSet { needsDisplay = true } }
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(option: AppTheme) {
        self.option = option
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    func update(selected: Bool, palette: ThemePalette) {
        self.selected = selected
        self.palette = palette
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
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
        let p = palette
        let cardRect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: 10, yRadius: 10)
        (selected ? p.focusAccentSoft : (hovered ? p.cardHoverBG : p.cardBG)).setFill()
        cardPath.fill()

        (selected ? p.focusAccent : p.border).setStroke()
        cardPath.lineWidth = selected ? 1.5 : 1
        cardPath.stroke()

        // Mini preview swatch
        let swatchRect = CGRect(x: 8, y: 8, width: bounds.width - 16, height: bounds.height - 34)
        let swatchPath = NSBezierPath(roundedRect: swatchRect, xRadius: 6, yRadius: 6)
        let previewPalette = option.palette

        NSGraphicsContext.saveGraphicsState()
        swatchPath.addClip()
        previewPalette.canvasBG.setFill()
        swatchRect.fill()

        let topStrip = CGRect(x: swatchRect.minX, y: swatchRect.minY, width: swatchRect.width, height: 12)
        previewPalette.topBarBG.setFill()
        topStrip.fill()

        // Mini black camera notch
        let camW: CGFloat = 26
        let camRect = CGRect(x: swatchRect.midX - camW / 2, y: swatchRect.minY - 2, width: camW, height: 10)
        NSColor.black.setFill()
        NSBezierPath(roundedRect: camRect, xRadius: 4, yRadius: 4).fill()

        // Mini focus dial + pill bars
        let dialRect = CGRect(x: swatchRect.minX + 12, y: topStrip.maxY + 8, width: 16, height: 16)
        previewPalette.focusAccent.setStroke()
        let ring = NSBezierPath(ovalIn: dialRect)
        ring.lineWidth = 2
        ring.stroke()

        previewPalette.cardBG.setFill()
        NSBezierPath(roundedRect: CGRect(x: dialRect.maxX + 9, y: dialRect.minY + 2, width: swatchRect.width - 52, height: 5),
                     xRadius: 2.5, yRadius: 2.5).fill()
        previewPalette.focusAccent.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: CGRect(x: dialRect.maxX + 9, y: dialRect.minY + 10, width: swatchRect.width - 60, height: 5),
                     xRadius: 2.5, yRadius: 2.5).fill()
        NSGraphicsContext.restoreGraphicsState()

        (p.isDark ? NSColor.white.withAlphaComponent(0.1) : NSColor.black.withAlphaComponent(0.08)).setStroke()
        swatchPath.lineWidth = 1
        swatchPath.stroke()

        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10.8, weight: selected ? .semibold : .medium),
            .foregroundColor: selected ? p.primaryText : p.secondaryText
        ]
        (option.title as NSString).draw(at: CGPoint(x: 9, y: bounds.height - 20), withAttributes: labelAttrs)

        if selected {
            let checkAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11, weight: .bold),
                .foregroundColor: p.focusAccent
            ]
            ("✓" as NSString).draw(at: CGPoint(x: bounds.width - 19, y: bounds.height - 21), withAttributes: checkAttrs)
        }
    }
}
