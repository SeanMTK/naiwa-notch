import AppKit

final class FocusView: FlippedView {
    var onRequestTextFocus: (() -> Void)?
    var onEditingChanged: ((Bool) -> Void)?
    var onCompleteLinkedTodo: ((UUID) -> Void)?

    var timerText: String { timer.formattedDisplayTime }
    private let timer: FocusTimer
    private let todoStore: TodoStore
    private let frogImage: NSImage
    private var theme: AppTheme = .darkNotch
    private var confirmCancelPending = false
    private var confirmResetWork: DispatchWorkItem?
    private var isEditingMinutes = false

    private let dialView = FocusDialView()
    private let minusButton = StyledPillButton()
    private let plusButton = StyledPillButton()
    private let minutesInput = NotchTextField()

    private var presetButtons: [StyledPillButton] = []
    private let bindTodoButton = StyledPillButton()
    private let primaryButton = StyledPillButton()
    private let secondaryButton = StyledPillButton()
    private let overtimeSwitch = CompactToggleSwitch()

    init(timer: FocusTimer, todoStore: TodoStore, frogImage: NSImage) {
        self.timer = timer
        self.todoStore = todoStore
        self.frogImage = frogImage
        super.init(frame: .zero)

        dialView.onAdjustMinutes = { [weak self] mins in
            self?.timer.setMinutes(mins)
        }
        dialView.onNudgeDelta = { [weak self] delta in
            self?.timer.nudgeMinutes(delta)
        }
        dialView.onTapTimeLabel = { [weak self] in
            self?.beginEditingMinutes()
        }
        addSubview(dialView)

        minusButton.titleText = "−"
        minusButton.font = .systemFont(ofSize: 14, weight: .medium)
        minusButton.cornerRadius = 11
        minusButton.onClick = { [weak self] in
            let step = NSEvent.modifierFlags.contains(.shift) ? -5 : -1
            self?.timer.nudgeMinutes(step)
        }
        addSubview(minusButton)

        plusButton.titleText = "+"
        plusButton.font = .systemFont(ofSize: 14, weight: .medium)
        plusButton.cornerRadius = 11
        plusButton.onClick = { [weak self] in
            let step = NSEvent.modifierFlags.contains(.shift) ? 5 : 1
            self?.timer.nudgeMinutes(step)
        }
        addSubview(plusButton)

        minutesInput.alignment = .center
        minutesInput.font = .monospacedDigitSystemFont(ofSize: 22, weight: .bold)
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

        for minutes in FocusTimer.presets {
            let btn = StyledPillButton()
            btn.titleText = "\(minutes)m"
            btn.font = .systemFont(ofSize: 11.5, weight: .semibold)
            btn.cornerRadius = 8
            btn.onClick = { [weak self] in self?.timer.setMinutes(minutes) }
            presetButtons.append(btn)
            addSubview(btn)
        }

        bindTodoButton.font = .systemFont(ofSize: 11, weight: .medium)
        bindTodoButton.cornerRadius = 9
        bindTodoButton.onClick = { [weak self] in self?.cycleBoundTodo() }
        addSubview(bindTodoButton)

        primaryButton.font = .systemFont(ofSize: 12.5, weight: .bold)
        primaryButton.cornerRadius = 10
        primaryButton.onClick = { [weak self] in self?.handlePrimaryAction() }
        addSubview(primaryButton)

        secondaryButton.font = .systemFont(ofSize: 11.5, weight: .semibold)
        secondaryButton.cornerRadius = 10
        secondaryButton.onClick = { [weak self] in self?.handleSecondaryAction() }
        addSubview(secondaryButton)

        overtimeSwitch.onToggle = { [weak self] isOn in
            self?.timer.allowOvertimeFlow = isOn
        }
        addSubview(overtimeSwitch)

        reload()
    }

    required init?(coder: NSCoder) { nil }

    func applyTheme(_ theme: AppTheme) {
        self.theme = theme
        reload()
    }

    func reload() {
        let p = theme.palette
        let state = timer.state

        if !state.isActive { resetConfirmCancel() }
        if state.isActive && isEditingMinutes { cancelMinutesInput() }

        dialView.isShortBreak = timer.isShortBreak
        dialView.update(
            theme: theme,
            state: state,
            targetMinutes: timer.targetMinutes,
            timeText: timer.formattedDisplayTime,
            remainingFraction: timer.remainingFraction,
            isEditing: isEditingMinutes
        )

        let showSetupControls = !state.isActive && !isCompletedState
        minusButton.isHidden = !showSetupControls
        plusButton.isHidden = !showSetupControls
        minusButton.bgColor = p.cardBG
        minusButton.borderColor = p.border
        minusButton.textColor = p.secondaryText
        plusButton.bgColor = p.cardBG
        plusButton.borderColor = p.border
        plusButton.textColor = p.secondaryText
        for button in [minusButton, plusButton] {
            button.borderWidth = p.isDark ? 1 : 1.5
        }
        bindTodoButton.useOutline(p, darkRadius: 9)
        primaryButton.useOutline(p, darkRadius: 10, paperWidth: 2, paperShadow: 2)
        secondaryButton.useOutline(p, darkRadius: 10)

        minutesInput.textColor = p.primaryText

        for (idx, btn) in presetButtons.enumerated() {
            let mins = FocusTimer.presets[idx]
            let isSelected = timer.targetMinutes == mins
            btn.isHidden = !showSetupControls
            btn.bgColor = isSelected ? (p.isDark ? p.focusAccentSoft : p.focusAccent) : p.cardBG
            btn.borderColor = isSelected ? p.focusAccentBorder : p.border
            btn.textColor = isSelected && p.isDark ? p.focusAccent : p.primaryText
            btn.useOutline(p, darkRadius: 8, paperWidth: 0)
        }

        // Bind-to-todo row
        bindTodoButton.isHidden = isCompletedState
        if state.isActive {
            bindTodoButton.isEnabled = false
            if let boundTitle = timer.linkedTodoTitle {
                bindTodoButton.titleText = tr("目标：\(boundTitle)", "Task: \(boundTitle)")
                bindTodoButton.bgColor = p.focusAccentSoft
                bindTodoButton.borderColor = p.focusAccentBorder
                bindTodoButton.textColor = p.primaryText
                bindTodoButton.dotColor = p.focusAccent
            } else {
                bindTodoButton.titleText = timer.isShortBreak ? tr("短休中 · 不计入专注时长", "On a break · Focus time paused") : state.isOvertime ? tr("心流正计时中，随时手动结束", "Flow time · Finish when ready") : tr("专注进行中 · 保持沉浸", "Focus session in progress")
                bindTodoButton.bgColor = p.cardBG
                bindTodoButton.borderColor = p.border
                bindTodoButton.textColor = p.secondaryText
                bindTodoButton.dotColor = p.focusAccent
            }
        } else if !isCompletedState {
            bindTodoButton.isEnabled = true
            let pending = todoStore.pendingItems
            if let id = timer.linkedTodoID, let item = pending.first(where: { $0.id == id }) {
                bindTodoButton.titleText = tr("关联：\(item.title)  ▾", "Task: \(item.title) ▾")
                bindTodoButton.bgColor = p.focusAccentSoft
                bindTodoButton.borderColor = p.focusAccentBorder
                bindTodoButton.textColor = p.primaryText
                bindTodoButton.dotColor = p.focusAccent
            } else {
                if timer.linkedTodoID != nil {
                    timer.linkedTodoID = nil
                    timer.linkedTodoTitle = nil
                }
                bindTodoButton.titleText = pending.isEmpty ? tr("暂无今日计划可关联（去待办添加）", "Add a task to link it here") : tr("◎ 关联一条今日计划（点击切换）", "◎ Link a task")
                bindTodoButton.bgColor = p.inputBG
                bindTodoButton.borderColor = p.border
                bindTodoButton.textColor = p.secondaryText
                bindTodoButton.dotColor = nil
            }
        }

        // Action buttons
        switch state {
        case .idle:
            primaryButton.iconKind = .play
            primaryButton.titleText = tr("开始专注", "Start Focus")
            primaryButton.bgColor = p.focusAccent
            primaryButton.hoverBGColor = p.focusAccentDeep
            primaryButton.borderColor = p.focusAccentDeep
            primaryButton.textColor = p.focusButtonText
            secondaryButton.isHidden = true

        case .running, .paused:
            primaryButton.iconKind = state == .running ? .pause : .play
            primaryButton.titleText = state == .running ? tr("暂停", "Pause") : tr("继续", "Resume")
            primaryButton.bgColor = p.focusAccentSoft
            primaryButton.hoverBGColor = nil
            primaryButton.borderColor = p.focusAccentBorder
            primaryButton.textColor = p.isDark ? p.focusAccent : p.primaryText

            secondaryButton.isHidden = false
            secondaryButton.iconKind = .none
            secondaryButton.titleText = confirmCancelPending ? tr("确认放弃?", "Discard session?") : tr("结束 / 放弃", "End session")
            secondaryButton.bgColor = confirmCancelPending ? p.dangerText.withAlphaComponent(0.16) : p.cardBG
            secondaryButton.borderColor = confirmCancelPending ? p.dangerText.withAlphaComponent(0.6) : p.border
            secondaryButton.textColor = confirmCancelPending ? p.dangerText : p.secondaryText

        case .overtimeRunning, .overtimePaused:
            primaryButton.iconKind = .none
            primaryButton.titleText = tr("✓ 完成本轮", "✓ Finish Session")
            primaryButton.bgColor = p.focusAccent
            primaryButton.hoverBGColor = p.focusAccentDeep
            primaryButton.borderColor = p.focusAccentDeep
            primaryButton.textColor = p.focusButtonText

            secondaryButton.isHidden = false
            secondaryButton.iconKind = state == .overtimeRunning ? .pause : .play
            secondaryButton.titleText = state == .overtimeRunning ? tr("暂停", "Pause") : tr("继续", "Resume")
            secondaryButton.bgColor = p.cardBG
            secondaryButton.borderColor = p.border
            secondaryButton.textColor = p.primaryText

        case .completed(_, let linkedID, _):
            if let linkedID, todoStore.pendingItems.contains(where: { $0.id == linkedID }) {
                primaryButton.iconKind = .todo
                primaryButton.titleText = tr("划掉关联待办", "Complete Linked Task")
            } else {
                primaryButton.iconKind = .play
                primaryButton.titleText = tr("再来一轮", "Start Again")
            }
            primaryButton.bgColor = p.focusAccent
            primaryButton.hoverBGColor = p.focusAccentDeep
            primaryButton.borderColor = p.focusAccentDeep
            primaryButton.textColor = p.focusButtonText

            secondaryButton.isHidden = false
            secondaryButton.iconKind = .none
            secondaryButton.titleText = tr("休息 5 分钟", "Take a 5-min Break")
            secondaryButton.bgColor = p.cardBG
            secondaryButton.borderColor = p.border
            secondaryButton.textColor = p.primaryText
        }
        if !p.isDark { primaryButton.borderColor = p.border }

        overtimeSwitch.isHidden = !state.isActive || timer.isShortBreak
        overtimeSwitch.isOn = timer.allowOvertimeFlow
        overtimeSwitch.onColor = p.focusAccent
        overtimeSwitch.offColor = p.isDark ? .hex(0x34312B) : p.inputBG
        overtimeSwitch.knobOnColor = p.focusButtonText
        overtimeSwitch.knobOffColor = p.isDark ? p.secondaryText : p.primaryText
        overtimeSwitch.trackBorder = p.isDark ? nil : p.border

        needsLayout = true
        needsDisplay = true
    }

    private var isCompletedState: Bool {
        if case .completed = timer.state { return true }
        return false
    }

    private var dialColumnRect: CGRect {
        let padX: CGFloat = 18
        let dialColW = min(206, max(168, bounds.width * 0.39))
        return CGRect(x: padX, y: 6, width: dialColW, height: bounds.height - 16)
    }

    private var rightColumnRect: CGRect {
        let left = dialColumnRect
        let padX: CGFloat = 18
        let gap: CGFloat = 14
        return CGRect(x: left.maxX + gap, y: 12, width: max(0, bounds.width - left.maxX - gap - padX), height: bounds.height - 24)
    }

    override func layout() {
        super.layout()
        let left = dialColumnRect
        let dialSize = min(136, min(left.width - 44, left.height - 22))
        let dialX = left.midX - dialSize / 2
        let dialY = left.minY + max(4, (left.height - 20 - dialSize) / 2)
        dialView.frame = CGRect(x: dialX, y: dialY, width: dialSize, height: dialSize)

        let nudgeSize: CGFloat = 22
        let nudgeY = dialView.frame.midY - nudgeSize / 2
        minusButton.frame = CGRect(x: max(left.minX, dialView.frame.minX - nudgeSize - 4), y: nudgeY, width: nudgeSize, height: nudgeSize)
        plusButton.frame = CGRect(x: min(left.maxX - nudgeSize, dialView.frame.maxX + 4), y: nudgeY, width: nudgeSize, height: nudgeSize)

        minutesInput.frame = CGRect(x: dialView.frame.midX - 42, y: dialView.frame.midY - 15, width: 84, height: 28)

        let r = rightColumnRect
        let presetGap: CGFloat = theme.palette.isDark ? 7 : 1
        let setupY = r.minY + (theme.palette.isDark ? 0 : 9)
        let presetW = floor((r.width - presetGap * 3) / 4)
        for (idx, btn) in presetButtons.enumerated() {
            btn.frame = CGRect(x: r.minX + CGFloat(idx) * (presetW + presetGap), y: setupY + 4, width: presetW, height: 28)
        }

        if timer.state.isActive {
            bindTodoButton.frame = CGRect(x: r.minX, y: r.minY + 4, width: r.width, height: 31)
            let btnGap: CGFloat = 8
            let secW: CGFloat = 98
            let primW = max(80, r.width - secW - btnGap)
            primaryButton.frame = CGRect(x: r.minX, y: r.minY + 44, width: primW, height: 34)
            secondaryButton.frame = CGRect(x: primaryButton.frame.maxX + btnGap, y: r.minY + 44, width: secW, height: 34)
            overtimeSwitch.frame = CGRect(x: r.maxX - 36, y: r.minY + 95, width: 28, height: 18)
        } else if isCompletedState {
            let btnGap: CGFloat = 8
            let secW: CGFloat = 98
            let primW = max(80, r.width - secW - btnGap)
            primaryButton.frame = CGRect(x: r.minX, y: r.minY + 62, width: primW, height: 35)
            secondaryButton.frame = CGRect(x: primaryButton.frame.maxX + btnGap, y: r.minY + 62, width: secW, height: 35)
        } else {
            bindTodoButton.frame = CGRect(x: r.minX, y: setupY + 42, width: r.width, height: 31)
            primaryButton.frame = CGRect(x: r.minX, y: setupY + 83, width: r.width, height: 35)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let p = theme.palette
        if p.isDark {
            p.canvasBG.setFill()
            bounds.fill()
        } else {
            PaperAppearance.draw(in: bounds)
        }

        let left = dialColumnRect
        let r = rightColumnRect

        if !p.isDark {
            p.border.setFill()
            let dividerX = (left.maxX + r.minX) / 2
            CGRect(x: dividerX - 1, y: r.minY, width: 2, height: r.height).fill()
            if !timer.state.isActive, !isCompletedState,
               let first = presetButtons.first, let last = presetButtons.last {
                first.frame.union(last.frame).insetBy(dx: -2, dy: -2).fill()
            }
        }

        // Dial footer caption
        let footText: String
        switch timer.state {
        case .idle:
            footText = tr("滚轮或拖拽圆环调时长", "Scroll or drag to set time")
        case .running, .paused:
            let pct = Int(round(timer.remainingFraction * 100))
            footText = tr("\(timer.estimatedFinishText) · 剩余 \(pct)%", "\(timer.estimatedFinishText) · \(pct)% left")
        case .overtimeRunning, .overtimePaused:
            footText = tr("已达目标时长 · 正在心流正计时", "Goal reached · Flow time")
        case .completed(let dur, _, _):
            footText = tr("本次完成 \(max(1, Int(round(dur / 60)))) 分钟", "\(max(1, Int(round(dur / 60)))) min focused")
        }
        let footAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10, weight: .regular),
            .foregroundColor: p.mutedText
        ]
        let footSize = (footText as NSString).size(withAttributes: footAttrs)
        (footText as NSString).draw(at: CGPoint(x: left.midX - footSize.width / 2, y: dialView.frame.maxY + 6),
                                    withAttributes: footAttrs)

        // Running state: overtime flow toggle row card
        if timer.state.isActive && !timer.isShortBreak {
            let rowRect = CGRect(x: r.minX, y: r.minY + 88, width: r.width, height: 31)
            let radius: CGFloat = p.isDark ? 8 : 0
            let path = NSBezierPath(roundedRect: rowRect, xRadius: radius, yRadius: radius)
            p.cardBG.setFill()
            path.fill()
            p.border.setStroke()
            path.lineWidth = p.isDark ? 1 : 1.5
            path.stroke()

            let labelAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10.8, weight: .regular),
                .foregroundColor: p.secondaryText
            ]
            (tr("到点后进入心流正计时", "Continue after time is up") as NSString).draw(at: CGPoint(x: rowRect.minX + 10, y: rowRect.minY + 8),
                                                   withAttributes: labelAttrs)
        }

        // Completed state card header
        if case .completed(let dur, _, let title) = timer.state {
            let cardRect = CGRect(x: r.minX, y: r.minY + 4, width: r.width, height: 48)
            let radius: CGFloat = p.isDark ? 10 : 0
            let path = NSBezierPath(roundedRect: cardRect, xRadius: radius, yRadius: radius)
            p.focusAccentSoft.setFill()
            path.fill()
            p.focusAccentBorder.setStroke()
            path.lineWidth = p.isDark ? 1 : 1.5
            path.stroke()

            let mainAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12, weight: .bold),
                .foregroundColor: p.primaryText
            ]
            let mins = max(1, Int(round(dur / 60)))
            (tr("✦ 专注完成！共 \(mins) 分钟", "✦ Focus complete · \(mins) min") as NSString).draw(at: CGPoint(x: cardRect.minX + 11, y: cardRect.minY + 7),
                                                       withAttributes: mainAttrs)
            let sub = title.map { tr("关联待办：\($0)", "Linked task: \($0)") } ?? tr("奶蛙已经在小屋里为你庆祝啦", "Naifrog is celebrating in the room")
            drawPanelLabel(sub, in: CGRect(x: cardRect.minX + 11, y: cardRect.minY + 24,
                                           width: cardRect.width - 22, height: 18),
                           color: p.secondaryText, size: 10.5, weight: .regular)
        }

        // Bottom frog & today's stats strip
        let footY = !p.isDark && timer.state == .idle ? primaryButton.frame.maxY + 10 : r.maxY - 19
        let statsText = tr("今日专注 \(timer.todayFocusMinutes) 分钟 · \(timer.todayCompletedSessions) 次", "Today: \(timer.todayFocusMinutes)m · \(timer.todayCompletedSessions)×")
        let statsAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium),
            .foregroundColor: p.mutedText
        ]
        let statsSize = (statsText as NSString).size(withAttributes: statsAttrs)
        if p.isDark {
            frogImage.draw(in: CGRect(x: r.minX, y: footY, width: 15, height: 15), from: .zero,
                           operation: .sourceOver, fraction: 1, respectFlipped: true,
                           hints: [.interpolation: NSImageInterpolation.none])
            let hookText = timer.state.isActive ? tr("刘海持续计时", "Notch timer") : tr("完成后奶蛙庆祝", "Frog celebrates")
            let hookWidth = r.width - statsSize.width - 27
            if hookWidth > 0 {
                drawPanelLabel(hookText, in: CGRect(x: r.minX + 20, y: footY + 1, width: hookWidth, height: 16),
                               color: p.secondaryText, size: 10.2, weight: .regular)
            }
        }
        (statsText as NSString).draw(at: CGPoint(x: r.maxX - statsSize.width, y: footY + 1), withAttributes: statsAttrs)
    }

    private func beginEditingMinutes() {
        guard !timer.state.isActive else { return }
        if isCompletedState { timer.dismissCompleted() }
        isEditingMinutes = true
        minutesInput.stringValue = "\(timer.targetMinutes)"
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
            timer.setMinutes(val)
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

    private func cycleBoundTodo() {
        let pending = todoStore.pendingItems
        guard !pending.isEmpty else { return }
        if let currentID = timer.linkedTodoID, let idx = pending.firstIndex(where: { $0.id == currentID }) {
            if idx + 1 < pending.count {
                let next = pending[idx + 1]
                timer.bindTodo(id: next.id, title: next.title)
            } else {
                timer.bindTodo(id: nil, title: nil)
            }
        } else {
            let first = pending[0]
            timer.bindTodo(id: first.id, title: first.title)
        }
        reload()
    }

    private func handlePrimaryAction() {
        switch timer.state {
        case .idle:
            timer.start()
        case .running, .paused:
            timer.togglePause()
        case .overtimeRunning, .overtimePaused:
            timer.finishOvertimeSession()
        case .completed(_, let linkedID, _):
            if let linkedID, todoStore.pendingItems.contains(where: { $0.id == linkedID }) {
                onCompleteLinkedTodo?(linkedID)
                timer.bindTodo(id: nil, title: nil)
                timer.dismissCompleted()
            } else {
                timer.start()
            }
        }
    }

    private func handleSecondaryAction() {
        switch timer.state {
        case .running, .paused:
            if confirmCancelPending {
                resetConfirmCancel()
                timer.cancel()
            } else {
                confirmCancelPending = true
                reload()
                let work = DispatchWorkItem { [weak self] in
                    self?.resetConfirmCancel()
                    self?.reload()
                }
                confirmResetWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: work)
            }
        case .overtimeRunning, .overtimePaused:
            timer.togglePause()
        case .completed:
            timer.startShortBreak(minutes: 5)
        case .idle:
            break
        }
    }

    private func resetConfirmCancel() {
        confirmResetWork?.cancel()
        confirmResetWork = nil
        confirmCancelPending = false
    }
}

/// Interactive circular focus dial supporting drag-to-adjust, scroll-wheel adjustment, and tap-to-edit.
private final class FocusDialView: FlippedView {
    var onAdjustMinutes: ((Int) -> Void)?
    var onNudgeDelta: ((Int) -> Void)?
    var onTapTimeLabel: (() -> Void)?

    private var theme: AppTheme = .darkNotch
    private var state: FocusTimer.State = .idle
    private var targetMinutes: Int = 25
    private var timeText: String = "25:00"
    private var remainingFraction: CGFloat = 25.0 / 60.0
    private var isEditing = false
    var isShortBreak = false
    private var draggingRing = false
    private var lastDragAngle: CGFloat = 0
    private var fractionalMinutes: CGFloat = 30
    private var scrollAccumulator: CGFloat = 0

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() {
        if !state.isActive { addCursorRect(bounds, cursor: .pointingHand) }
    }

    func update(theme: AppTheme, state: FocusTimer.State, targetMinutes: Int,
                timeText: String, remainingFraction: CGFloat, isEditing: Bool) {
        self.theme = theme
        self.state = state
        self.targetMinutes = targetMinutes
        if !draggingRing {
            self.fractionalMinutes = CGFloat(targetMinutes)
        }
        self.timeText = timeText
        self.remainingFraction = remainingFraction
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
        guard !state.isActive else { return }
        let p = convert(event.locationInWindow, from: nil)
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let dist = hypot(p.x - center.x, p.y - center.y)
        let ringRadius = min(bounds.width, bounds.height) / 2 - 11
        if abs(dist - ringRadius) <= 18 {
            draggingRing = true
            let angle = angleFromCenter(p)
            lastDragAngle = angle
            let exact = max(1.0, min(60.0, (angle / (.pi * 2)) * 60.0))
            fractionalMinutes = exact
            onAdjustMinutes?(max(1, min(60, Int(round(exact)))))
        } else if dist < ringRadius - 12 {
            onTapTimeLabel?()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard draggingRing, !state.isActive else { return }
        let p = convert(event.locationInWindow, from: nil)
        let angle = angleFromCenter(p)
        var delta = angle - lastDragAngle
        if delta > .pi { delta -= .pi * 2 }
        if delta < -.pi { delta += .pi * 2 }
        lastDragAngle = angle

        let deltaMinutes = (delta / (.pi * 2)) * 60.0
        fractionalMinutes = max(CGFloat(FocusTimer.minMinutes),
                                min(CGFloat(FocusTimer.maxMinutes), fractionalMinutes + deltaMinutes))
        let rounded = Int(round(fractionalMinutes))
        if rounded != targetMinutes {
            onAdjustMinutes?(rounded)
        } else {
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        draggingRing = false
        fractionalMinutes = CGFloat(targetMinutes)
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) {
        guard !state.isActive else { return }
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
        let radius = min(bounds.width, bounds.height) / 2 - 11
        guard radius > 9 else { return }
        let ringWidth: CGFloat = p.isDark ? 5.2 : 7
        func circle(_ radius: CGFloat) -> CGRect {
            CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
        }

        // Outer track ring
        cg.saveGState()
        if !p.isDark {
            cg.setFillColor(p.inputBG.cgColor)
            cg.fillEllipse(in: circle(radius + ringWidth / 2))
        }
        cg.setLineWidth(ringWidth)
        cg.setStrokeColor(p.dialTrack.cgColor)
        cg.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
        cg.strokePath()

        // Inner subtle tick circle when idle
        if !state.isActive && p.isDark {
            cg.setLineWidth(1.2)
            cg.setLineDash(phase: 0, lengths: [1.5, 6.2])
            cg.setStrokeColor(p.dialTick.cgColor)
            cg.addArc(center: center, radius: radius - 9, startAngle: 0, endAngle: .pi * 2, clockwise: false)
            cg.strokePath()
            cg.setLineDash(phase: 0, lengths: [])
        }

        // Progress arc (butter yellow) — silky continuous angle while dragging
        let idleFraction: CGFloat
        if !state.isActive {
            let value = draggingRing ? fractionalMinutes : CGFloat(targetMinutes)
            if value <= 60 {
                idleFraction = value / 60.0
            } else {
                let rem = value.truncatingRemainder(dividingBy: 60)
                idleFraction = rem == 0 ? 1.0 : rem / 60.0
            }
        } else {
            idleFraction = remainingFraction
        }
        let fraction = max(0.015, min(1, idleFraction))
        let startAngle = -CGFloat.pi / 2
        let endAngle = startAngle + fraction * .pi * 2
        let arcColor: NSColor
        if state.isPaused {
            arcColor = p.focusAccent.withAlphaComponent(0.5)
        } else if state.isOvertime {
            arcColor = p.todoAccent
        } else {
            arcColor = p.focusAccent
        }
        cg.setLineWidth(ringWidth)
        cg.setLineCap(.round)
        cg.setStrokeColor(arcColor.cgColor)
        cg.addArc(center: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: false)
        cg.strokePath()
        if !p.isDark {
            cg.setStrokeColor(p.border.cgColor)
            cg.setLineWidth(1.5)
            cg.strokeEllipse(in: circle(radius + ringWidth / 2))
            cg.strokeEllipse(in: circle(radius - ringWidth / 2))
        }

        // Draggable handle dot in idle setup state
        if !state.isActive {
            let knobX = center.x + radius * cos(endAngle)
            let knobY = center.y + radius * sin(endAngle)
            let knobRect = CGRect(x: knobX - 5, y: knobY - 5, width: 10, height: 10)
            cg.setFillColor(p.focusAccent.cgColor)
            cg.fillEllipse(in: knobRect)
            cg.setStrokeColor((p.isDark ? p.canvasBG : p.border).cgColor)
            cg.setLineWidth(p.isDark ? 2 : 1.5)
            cg.strokeEllipse(in: knobRect)
        }
        cg.restoreGState()

        guard !isEditing else { return }

        // Center digital countdown
        let fontSize: CGFloat = timeText.count > 5 ? 23 : (p.isDark ? 27 : 32)
        let timeAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: p.isDark ? .semibold : .bold),
            .foregroundColor: p.primaryText
        ]
        let tSize = (timeText as NSString).size(withAttributes: timeAttrs)
        (timeText as NSString).draw(at: CGPoint(x: center.x - tSize.width / 2, y: center.y - tSize.height / 2 - 6),
                                    withAttributes: timeAttrs)

        // Sub status label under numbers
        let subText: String
        let subColor: NSColor
        switch state {
        case .idle:
            subText = tr("点击数字直输", "Click to type")
            subColor = p.mutedText
        case .running:
            subText = isShortBreak ? tr("● 短休中", "● On a break") : tr("● 专注中", "● Focusing")
            subColor = p.isDark ? p.focusAccent : p.primaryText
        case .paused:
            subText = tr("已暂停", "Paused")
            subColor = p.secondaryText
        case .overtimeRunning:
            subText = tr("● 心流超时", "● Flow time")
            subColor = p.isDark ? p.todoAccent : p.primaryText
        case .overtimePaused:
            subText = tr("心流已暂停", "Flow paused")
            subColor = p.secondaryText
        case .completed:
            subText = tr("✦ 已完成", "✦ Done")
            subColor = p.isDark ? p.focusAccent : p.primaryText
        }
        let subAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9.8, weight: .medium),
            .foregroundColor: subColor
        ]
        let sSize = (subText as NSString).size(withAttributes: subAttrs)
        (subText as NSString).draw(at: CGPoint(x: center.x - sSize.width / 2, y: center.y + tSize.height / 2 - 4),
                                   withAttributes: subAttrs)
    }
}
