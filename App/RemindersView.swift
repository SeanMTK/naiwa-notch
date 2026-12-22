import AppKit

/// Event Reminders page (3rd top-left icon): built-in Water & Exercise reminders with
/// smooth 1-minute Focus-style interval selection and live preview trigger.
final class RemindersView: FlippedView {
    var onRequestTextFocus: (() -> Void)?
    var onEditingChanged: ((Bool) -> Void)?
    var onPreviewReminder: ((ReminderKind) -> Void)?

    private let manager: ReminderManager
    private var theme: AppTheme = .darkNotch
    private var selectedKind: ReminderKind = .water
    private var isEditingMinutes = false

    private let waterCard = ReminderKindCard(kind: .water)
    private let exerciseCard = ReminderKindCard(kind: .exercise)

    private let dialView = ReminderIntervalDialView()
    private let minusButton = StyledPillButton()
    private let plusButton = StyledPillButton()
    private let minutesInput = NotchTextField()
    private var presetButtons: [StyledPillButton] = []
    private let previewButton = StyledPillButton()

    init(manager: ReminderManager) {
        self.manager = manager
        super.init(frame: .zero)

        waterCard.onSelect = { [weak self] in self?.selectKind(.water) }
        waterCard.onToggle = { [weak self] enabled in self?.manager.setEnabled(enabled, for: .water) }
        addSubview(waterCard)

        exerciseCard.onSelect = { [weak self] in self?.selectKind(.exercise) }
        exerciseCard.onToggle = { [weak self] enabled in self?.manager.setEnabled(enabled, for: .exercise) }
        addSubview(exerciseCard)

        dialView.onAdjustMinutes = { [weak self] mins in
            guard let self else { return }
            self.manager.setInterval(mins, for: self.selectedKind)
        }
        dialView.onNudgeDelta = { [weak self] delta in
            guard let self else { return }
            self.manager.nudgeInterval(delta, for: self.selectedKind)
        }
        dialView.onTapTimeLabel = { [weak self] in self?.beginEditingMinutes() }
        addSubview(dialView)

        minusButton.titleText = "−"
        minusButton.font = .systemFont(ofSize: 13.5, weight: .medium)
        minusButton.cornerRadius = 10
        minusButton.onClick = { [weak self] in
            guard let self else { return }
            let step = NSEvent.modifierFlags.contains(.shift) ? -5 : -1
            self.manager.nudgeInterval(step, for: self.selectedKind)
        }
        addSubview(minusButton)

        plusButton.titleText = "+"
        plusButton.font = .systemFont(ofSize: 13.5, weight: .medium)
        plusButton.cornerRadius = 10
        plusButton.onClick = { [weak self] in
            guard let self else { return }
            let step = NSEvent.modifierFlags.contains(.shift) ? 5 : 1
            self.manager.nudgeInterval(step, for: self.selectedKind)
        }
        addSubview(plusButton)

        minutesInput.alignment = .center
        minutesInput.font = .monospacedDigitSystemFont(ofSize: 19, weight: .bold)
        minutesInput.isHidden = true
        minutesInput.onRequestFocus = { [weak self] in self?.onRequestTextFocus?() }
        minutesInput.onEditingChanged = { [weak self] editing in
            guard let self else { return }
            self.onEditingChanged?(editing)
            if !editing && self.isEditingMinutes {
                self.commitMinutesInput()
            }
        }
        minutesInput.onSubmit = { [weak self] _ in self?.commitMinutesInput() }
        minutesInput.onCancelEdit = { [weak self] in self?.cancelMinutesInput() }
        addSubview(minutesInput)

        for mins in ReminderManager.presets {
            let btn = StyledPillButton()
            btn.titleText = "\(mins)m"
            btn.font = .systemFont(ofSize: 10.5, weight: .semibold)
            btn.cornerRadius = 7
            btn.onClick = { [weak self] in
                guard let self else { return }
                self.manager.setInterval(mins, for: self.selectedKind)
            }
            presetButtons.append(btn)
            addSubview(btn)
        }

        previewButton.iconKind = .play
        previewButton.titleText = tr("立即试播", "Preview")
        previewButton.font = .systemFont(ofSize: 10.5, weight: .semibold)
        previewButton.cornerRadius = 7
        previewButton.onClick = { [weak self] in
            guard let self else { return }
            self.onPreviewReminder?(self.selectedKind)
        }
        addSubview(previewButton)

        reload()
    }

    required init?(coder: NSCoder) { nil }

    func applyTheme(_ theme: AppTheme) {
        self.theme = theme
        reload()
    }

    private func selectKind(_ kind: ReminderKind) {
        if isEditingMinutes { cancelMinutesInput() }
        selectedKind = kind
        reload()
    }

    func reload() {
        let p = theme.palette
        let waterCfg = manager.config(for: .water)
        let exCfg = manager.config(for: .exercise)

        waterCard.update(
            config: waterCfg,
            remainingText: manager.formattedRemaining(for: .water),
            selected: selectedKind == .water,
            theme: theme
        )
        exerciseCard.update(
            config: exCfg,
            remainingText: manager.formattedRemaining(for: .exercise),
            selected: selectedKind == .exercise,
            theme: theme
        )

        let activeCfg = manager.config(for: selectedKind)
        let accent = p.isDark ? selectedKind.accentColor : p.focusAccent

        dialView.update(
            theme: theme,
            minutes: activeCfg.intervalMinutes,
            enabled: activeCfg.isEnabled,
            accentColor: accent,
            isEditing: isEditingMinutes
        )

        for btn in [minusButton, plusButton] {
            btn.bgColor = p.cardBG
            btn.borderColor = p.border
            btn.textColor = p.isDark ? p.secondaryText : p.primaryText
            btn.useOutline(p, darkRadius: 10)
        }
        minutesInput.textColor = p.primaryText

        for (idx, btn) in presetButtons.enumerated() {
            let mins = ReminderManager.presets[idx]
            let isMatch = activeCfg.intervalMinutes == mins
            btn.bgColor = isMatch ? (p.isDark ? accent.withAlphaComponent(0.18) : accent) : p.cardBG
            btn.borderColor = isMatch && p.isDark ? accent.withAlphaComponent(0.65) : p.border
            btn.textColor = p.isDark ? (isMatch ? accent : p.secondaryText) : p.primaryText
            btn.useOutline(p, darkRadius: 7)
        }

        previewButton.bgColor = p.isDark ? accent.withAlphaComponent(0.18) : accent
        previewButton.borderColor = p.isDark ? accent.withAlphaComponent(0.55) : p.border
        previewButton.textColor = p.isDark ? accent : p.focusButtonText
        previewButton.useOutline(p, darkRadius: 7, paperWidth: 2, paperShadow: 2)

        needsDisplay = true
    }

    private var leftColRect: CGRect {
        let padX: CGFloat = 16
        let gap: CGFloat = 14
        let w = floor((bounds.width - padX * 2 - gap) * 0.44)
        return CGRect(x: padX, y: 10, width: w, height: bounds.height - 20)
    }

    private var rightColRect: CGRect {
        let l = leftColRect
        let padX: CGFloat = 16
        let gap: CGFloat = 14
        return CGRect(x: l.maxX + gap, y: 10, width: max(0, bounds.width - l.maxX - gap - padX), height: bounds.height - 20)
    }

    override func layout() {
        super.layout()
        let l = leftColRect
        let cardGap: CGFloat = 8
        let cardH = floor((l.height - 50 - cardGap) / 2)
        waterCard.frame = CGRect(x: l.minX, y: l.minY + 25, width: l.width, height: cardH)
        exerciseCard.frame = CGRect(x: l.minX, y: waterCard.frame.maxY + cardGap, width: l.width, height: cardH)

        let r = rightColRect
        let dialSize = min(134, r.height - 50, max(86, r.width - 146))
        let dialX = r.minX + 26
        let dialY = floor(r.midY - dialSize / 2)
        dialView.frame = CGRect(x: dialX, y: dialY, width: dialSize, height: dialSize)

        let nudgeSize: CGFloat = 20
        let nudgeY = dialView.frame.midY - nudgeSize / 2
        minusButton.frame = CGRect(x: max(r.minX, dialView.frame.minX - nudgeSize - 4), y: nudgeY, width: nudgeSize, height: nudgeSize)
        plusButton.frame = CGRect(x: dialView.frame.maxX + 4, y: nudgeY, width: nudgeSize, height: nudgeSize)
        minutesInput.frame = CGRect(x: dialView.frame.midX - 32, y: dialView.frame.midY - 13, width: 64, height: 24)

        // Preset 2x2 grid to the right of the dial
        let gridX = plusButton.frame.maxX + 10
        let gridW = r.maxX - gridX
        let pGap: CGFloat = 6
        let pW = floor((gridW - pGap) / 2)
        let pH = min(32, floor((dialSize - 16) / 3))
        let gridY = floor(r.midY - (3 * pH + 16) / 2)
        for (idx, btn) in presetButtons.enumerated() {
            let col = idx % 2
            let row = idx / 2
            btn.frame = CGRect(x: gridX + CGFloat(col) * (pW + pGap),
                               y: gridY + CGFloat(row) * (pH + pGap),
                               width: pW, height: pH)
        }

        previewButton.frame = CGRect(x: gridX, y: gridY + (pH + pGap) * 2 + 4, width: gridW, height: pH)
    }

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

        // Center divider
        let divX = l.maxX + (r.minX - l.maxX) / 2
        (p.isDark ? p.divider : p.border).setFill()
        let lineWidth: CGFloat = p.isDark ? 1 : 2
        CGRect(x: divX - lineWidth / 2, y: l.minY + 4, width: lineWidth, height: l.height - 8).fill()

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .bold),
            .foregroundColor: p.primaryText
        ]
        (tr("事件提醒", "Reminders") as NSString).draw(at: CGPoint(x: l.minX + 2, y: l.minY + 1), withAttributes: titleAttrs)

        let activeCfg = manager.config(for: selectedKind)
        let rightHead = selectedKind == .water ? tr("喝水间隔", "Water interval") : tr("运动间隔", "Exercise interval")
        (rightHead as NSString).draw(at: CGPoint(x: r.minX + 2, y: r.minY + 1), withAttributes: titleAttrs)

        // Subtle note below cards on left
        let tipAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9.5, weight: .regular),
            .foregroundColor: p.mutedText
        ]
        (tr("到点后自动展开小屋并播放奶蛙动作", "Opens the room to remind you") as NSString).draw(
            at: CGPoint(x: l.minX + 2, y: l.maxY - 15),
            withAttributes: tipAttrs
        )

        // Bottom status strip under dial on right
        let statusY = r.maxY - 15
        let statusText: String
        if activeCfg.isEnabled, let nextClock = manager.nextFireClockText(for: selectedKind) {
            statusText = "\(nextClock) · \(selectedKind.shortActionNote)"
        } else {
            statusText = tr("拖动圆环或滚动调节，范围 1–240 分钟", "Drag or scroll · 1–240 min")
        }
        let statusAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9.8, weight: .regular),
            .foregroundColor: activeCfg.isEnabled ? p.secondaryText : p.mutedText
        ]
        (statusText as NSString).draw(
            in: CGRect(x: r.minX + 2, y: statusY, width: r.width - 4, height: 30),
            withAttributes: statusAttrs
        )
    }

    private func beginEditingMinutes() {
        isEditingMinutes = true
        minutesInput.stringValue = "\(manager.config(for: selectedKind).intervalMinutes)"
        minutesInput.isHidden = false
        reload()
        onRequestTextFocus?()
        window?.makeFirstResponder(minutesInput)
        minutesInput.selectText(nil)
    }

    private func commitMinutesInput() {
        guard isEditingMinutes else { return }
        isEditingMinutes = false
        minutesInput.isHidden = true
        let digits = minutesInput.stringValue.filter(\.isNumber)
        if let val = Int(digits), val > 0 {
            manager.setInterval(val, for: selectedKind)
        }
        window?.makeFirstResponder(nil)
        onEditingChanged?(false)
        reload()
    }

    private func cancelMinutesInput() {
        isEditingMinutes = false
        minutesInput.isHidden = true
        reload()
    }
}

private final class ReminderKindCard: FlippedView {
    let kind: ReminderKind
    var onSelect: (() -> Void)?
    var onToggle: ((Bool) -> Void)?

    private var config: ReminderConfig
    private var remainingText: String?
    private var selected = false
    private var theme: AppTheme = .darkNotch
    private var hovered = false { didSet { needsDisplay = true } }
    private var tracking: NSTrackingArea?

    private let toggleSwitch = CompactToggleSwitch()

    init(kind: ReminderKind) {
        self.kind = kind
        self.config = ReminderConfig(kind: kind, isEnabled: false, intervalMinutes: kind.defaultIntervalMinutes)
        super.init(frame: .zero)
        toggleSwitch.onToggle = { [weak self] isOn in
            self?.onToggle?(isOn)
        }
        addSubview(toggleSwitch)
    }

    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func update(config: ReminderConfig, remainingText: String?, selected: Bool, theme: AppTheme) {
        self.config = config
        self.remainingText = remainingText
        self.selected = selected
        self.theme = theme
        let p = theme.palette
        toggleSwitch.isOn = config.isEnabled
        toggleSwitch.onColor = p.isDark ? kind.accentColor : p.focusAccent
        toggleSwitch.offColor = p.isDark ? .hex(0x34312B) : p.inputBG
        toggleSwitch.knobOnColor = p.isDark ? .hex(0xFFFDF8) : p.focusButtonText
        toggleSwitch.knobOffColor = p.isDark ? p.secondaryText : p.primaryText
        toggleSwitch.trackBorder = p.isDark ? nil : p.border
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
        if toggleSwitch.frame.insetBy(dx: -4, dy: -4).contains(pt) { return }
        onSelect?()
    }

    override func layout() {
        super.layout()
        toggleSwitch.frame = CGRect(x: bounds.width - 38, y: (bounds.height - 18) / 2, width: 28, height: 18)
    }

    override func draw(_ dirtyRect: NSRect) {
        let p = theme.palette
        let accent = kind.accentColor
        let rect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let path = NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10)

        if !p.isDark {
            let card = NSBezierPath(rect: bounds.insetBy(dx: 1, dy: 1))
            (selected ? p.focusAccentSoft : (hovered ? p.cardHoverBG : p.cardBG)).setFill()
            card.fill()
            p.border.setStroke()
            card.lineWidth = selected ? 2 : 1.5
            card.stroke()
        } else if selected {
            accent.withAlphaComponent(0.13).setFill()
            path.fill()
            accent.withAlphaComponent(0.7).setStroke()
            path.lineWidth = 1.4
            path.stroke()
        } else {
            (hovered ? p.cardHoverBG : p.cardBG).setFill()
            path.fill()
            p.border.setStroke()
            path.lineWidth = 1
            path.stroke()
        }

        // Left icon badge
        let badgeRect = CGRect(x: 10, y: (bounds.height - 28) / 2, width: 28, height: 28)
        if p.isDark {
            accent.withAlphaComponent(0.2).setFill()
            NSBezierPath(roundedRect: badgeRect, xRadius: 8, yRadius: 8).fill()
        } else {
            (selected ? p.focusAccent : p.todoAccentSoft).setFill()
            badgeRect.fill()
        }
        drawKindGlyph(in: badgeRect, color: p.isDark ? accent : p.primaryText)

        // Title & status
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11.8, weight: .semibold),
            .foregroundColor: p.primaryText
        ]
        (kind.title as NSString).draw(at: CGPoint(x: 46, y: bounds.midY - 18), withAttributes: titleAttrs)

        let subText: String
        let subColor: NSColor
        if config.isEnabled {
            if let rem = remainingText {
                subText = tr("每 \(config.intervalMinutes)m · 剩 \(rem)", "Every \(config.intervalMinutes)m · \(rem) left")
            } else {
                subText = tr("已开启 · 每 \(config.intervalMinutes) 分钟", "On · Every \(config.intervalMinutes) min")
            }
            subColor = p.isDark ? accent : p.secondaryText
        } else {
            subText = tr("未开启 · 设 \(config.intervalMinutes) 分钟", "Off · \(config.intervalMinutes) min")
            subColor = p.mutedText
        }
        let subAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 9.8, weight: .medium),
            .foregroundColor: subColor
        ]
        (subText as NSString).draw(in: CGRect(x: 46, y: bounds.midY + 1, width: max(0, bounds.width - 54), height: 15),
                                   withAttributes: subAttrs)
    }

    private func drawKindGlyph(in rect: CGRect, color: NSColor) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        cg.saveGState()
        cg.setStrokeColor(color.cgColor)
        cg.setFillColor(color.cgColor)
        cg.setLineCap(.round)
        cg.setLineJoin(.round)
        let cx = rect.midX, cy = rect.midY
        switch kind {
        case .water:
            // Crisp water droplet
            let drop = CGMutablePath()
            drop.move(to: CGPoint(x: cx, y: cy - 6.5))
            drop.addCurve(to: CGPoint(x: cx + 4.8, y: cy + 1.5),
                          control1: CGPoint(x: cx + 2.2, y: cy - 3.2),
                          control2: CGPoint(x: cx + 4.8, y: cy - 0.8))
            drop.addArc(center: CGPoint(x: cx, y: cy + 1.5), radius: 4.8,
                        startAngle: 0, endAngle: .pi, clockwise: false)
            drop.addCurve(to: CGPoint(x: cx, y: cy - 6.5),
                          control1: CGPoint(x: cx - 4.8, y: cy - 0.8),
                          control2: CGPoint(x: cx - 2.2, y: cy - 3.2))
            cg.addPath(drop)
            cg.setLineWidth(1.5)
            cg.strokePath()
        case .exercise:
            // Crisp dumbbell icon
            cg.setLineWidth(1.8)
            cg.move(to: CGPoint(x: cx - 4.2, y: cy))
            cg.addLine(to: CGPoint(x: cx + 4.2, y: cy))
            cg.strokePath()
            cg.fill(CGRect(x: cx - 7.0, y: cy - 4.2, width: 2.6, height: 8.4))
            cg.fill(CGRect(x: cx + 4.4, y: cy - 4.2, width: 2.6, height: 8.4))
            cg.fill(CGRect(x: cx - 9.0, y: cy - 2.8, width: 1.6, height: 5.6))
            cg.fill(CGRect(x: cx + 7.4, y: cy - 2.8, width: 1.6, height: 5.6))
        }
        cg.restoreGState()
    }
}

/// Smooth 1-minute draggable circular interval dial matching FocusDialView's feel.
private final class ReminderIntervalDialView: FlippedView {
    var onAdjustMinutes: ((Int) -> Void)?
    var onNudgeDelta: ((Int) -> Void)?
    var onTapTimeLabel: (() -> Void)?

    private var theme: AppTheme = .darkNotch
    private var minutes: Int = 45
    private var enabled = false
    private var accentColor: NSColor = .hex(0x5DA9D6)
    private var isEditing = false

    private var draggingRing = false
    private var lastDragAngle: CGFloat = 0
    private var fractionalMinutes: CGFloat = 45
    private var scrollAccumulator: CGFloat = 0

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

    func update(theme: AppTheme, minutes: Int, enabled: Bool, accentColor: NSColor, isEditing: Bool) {
        self.theme = theme
        self.minutes = minutes
        if !draggingRing { self.fractionalMinutes = CGFloat(minutes) }
        self.enabled = enabled
        self.accentColor = accentColor
        self.isEditing = isEditing
        needsDisplay = true
    }

    private func angleFromCenter(_ point: CGPoint) -> CGFloat {
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        var angle = atan2(point.y - center.y, point.x - center.x) + .pi / 2
        if angle < 0 { angle += .pi * 2 }
        return angle
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let dist = hypot(p.x - center.x, p.y - center.y)
        let ringRadius = min(bounds.width, bounds.height) / 2 - 9
        if abs(dist - ringRadius) <= 16 {
            draggingRing = true
            let angle = angleFromCenter(p)
            lastDragAngle = angle
            let exact = max(1.0, min(120.0, (angle / (.pi * 2)) * 120.0))
            fractionalMinutes = exact
            onAdjustMinutes?(max(1, min(120, Int(round(exact)))))
        } else if dist < ringRadius - 10 {
            onTapTimeLabel?()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard draggingRing else { return }
        let p = convert(event.locationInWindow, from: nil)
        let angle = angleFromCenter(p)
        var delta = angle - lastDragAngle
        if delta > .pi { delta -= .pi * 2 }
        if delta < -.pi { delta += .pi * 2 }
        lastDragAngle = angle

        let deltaMinutes = (delta / (.pi * 2)) * 120.0
        fractionalMinutes = max(CGFloat(ReminderManager.minMinutes),
                                min(CGFloat(ReminderManager.maxMinutes), fractionalMinutes + deltaMinutes))
        let rounded = Int(round(fractionalMinutes))
        if rounded != minutes {
            onAdjustMinutes?(rounded)
        } else {
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        draggingRing = false
        fractionalMinutes = CGFloat(minutes)
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 6
        scrollAccumulator += delta
        let threshold: CGFloat = 12
        if abs(scrollAccumulator) >= threshold {
            let steps = Int(scrollAccumulator / threshold)
            scrollAccumulator -= CGFloat(steps) * threshold
            onNudgeDelta?(steps > 0 ? 1 : -1)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        let p = theme.palette
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let radius = min(bounds.width, bounds.height) / 2 - 9
        guard radius > 9 else { return }
        let ringWidth: CGFloat = p.isDark ? 4.5 : 7
        func circle(_ r: CGFloat) -> CGRect {
            CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
        }

        cg.saveGState()
        if !p.isDark {
            cg.setFillColor(p.inputBG.cgColor)
            cg.fillEllipse(in: circle(radius))
        }
        cg.setLineWidth(ringWidth)
        cg.setStrokeColor(p.dialTrack.cgColor)
        cg.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
        cg.strokePath()

        let val = draggingRing ? fractionalMinutes : CGFloat(minutes)
        let frac: CGFloat
        if val <= 120 {
            frac = val / 120.0
        } else {
            let rem = val.truncatingRemainder(dividingBy: 120)
            frac = rem == 0 ? 1.0 : rem / 120.0
        }
        let clamped = max(0.015, min(1, frac))
        let startAngle = -CGFloat.pi / 2
        let endAngle = startAngle + clamped * .pi * 2

        let stroke = enabled || !p.isDark ? accentColor : accentColor.withAlphaComponent(0.55)
        cg.setLineCap(.round)
        cg.setStrokeColor(stroke.cgColor)
        cg.addArc(center: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: false)
        cg.strokePath()
        if !p.isDark {
            cg.setStrokeColor(p.border.cgColor)
            cg.setLineWidth(1.5)
            cg.strokeEllipse(in: circle(radius + ringWidth / 2))
            cg.strokeEllipse(in: circle(radius - ringWidth / 2))
        }

        let knobX = center.x + radius * cos(endAngle)
        let knobY = center.y + radius * sin(endAngle)
        cg.setFillColor(stroke.cgColor)
        cg.fillEllipse(in: CGRect(x: knobX - 4.2, y: knobY - 4.2, width: 8.4, height: 8.4))
        cg.setStrokeColor((p.isDark ? p.canvasBG : p.border).cgColor)
        cg.setLineWidth(1.6)
        cg.strokeEllipse(in: CGRect(x: knobX - 4.2, y: knobY - 4.2, width: 8.4, height: 8.4))
        cg.restoreGState()

        guard !isEditing else { return }

        let numAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 20, weight: .bold),
            .foregroundColor: p.primaryText
        ]
        let str = "\(minutes)m" as NSString
        let ns = str.size(withAttributes: numAttrs)
        str.draw(at: CGPoint(x: center.x - ns.width / 2, y: center.y - ns.height / 2 - 5), withAttributes: numAttrs)

        let subAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 8.8, weight: .medium),
            .foregroundColor: p.mutedText
        ]
        let sub = tr("点击直输", "Click to type") as NSString
        let ss = sub.size(withAttributes: subAttrs)
        sub.draw(at: CGPoint(x: center.x - ss.width / 2, y: center.y + ns.height / 2 - 4), withAttributes: subAttrs)
    }
}
