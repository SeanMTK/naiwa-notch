import AppKit
import QuartzCore

/// Root notch container view that clips all content (Room, Focus, To-Do, Settings)
/// to the animated Tabbi notch outline, draws the collapsed frog head + right-wing focus ring (Scheme A),
/// and hosts the persistent top-left (Focus, To-Do) and top-right (Back to Room, Settings) navigation bar.
final class NotchContainerView: FlippedView {
    var onHeaderClick: (() -> Void)?
    var onCloseSwipe: (() -> Void)?
    var onSelectPage: ((NotchPage) -> Void)?

    var metrics: NotchMetrics {
        didSet {
            roomView.metrics = metrics
            needsLayout = true
            updateMask()
        }
    }

    var frogAway = false {
        didSet {
            collapsedOverlay.frogAway = frogAway
            collapsedOverlay.musicHead.alphaValue = frogAway ? 0 : 1
            updateAppearanceForLook()
        }
    }

    var look: NotchLook {
        didSet {
            updateAppearanceForLook()
        }
    }

    var activePage: NotchPage = .room {
        didSet {
            if oldValue != activePage {
                updatePageVisibility(animated: look.roomAlpha >= 0.99)
            }
            updateChromeStyle()
        }
    }

    var theme: AppTheme = .darkNotch {
        didSet {
            roomView.theme = theme
            updateChromeStyle()
            needsDisplay = true
        }
    }

    var collapsedFocusActive: Bool = false {
        didSet {
            collapsedOverlay.needsDisplay = true
            if oldValue != collapsedFocusActive && activePage == .room { updateChromeStyle() }
        }
    }
    var collapsedFocusFraction: CGFloat = 0 { didSet { collapsedOverlay.needsDisplay = true } }
    var collapsedFocusText: String = "" { didSet { collapsedOverlay.needsDisplay = true } }
    var collapsedFocusPaused: Bool = false { didSet { collapsedOverlay.needsDisplay = true } }
    var collapsedFocusOvertime: Bool = false { didSet { collapsedOverlay.needsDisplay = true } }

    var hasActiveReminders: Bool = false {
        didSet {
            if oldValue != hasActiveReminders { updateChromeStyle() }
        }
    }

    let roomView: RoomCanvas
    let focusView: FocusView
    let todoView: TodoView
    let remindersView: RemindersView
    let musicView = MusicView()
    let settingsView: SettingsView

    private let maskLayer = CAShapeLayer()
    private let collapsedOverlay: CollapsedNotchOverlay
    private let expandedHost = ExpandedCanvasView()
    private let contentHost = FlippedView()
    private let cameraCutout = CameraCutoutView()
    private let headerButton = ClearActionButton()
    private let focusNavButton = StyledPillButton()
    private let todoNavButton = StyledPillButton()
    private let remindersNavButton = StyledPillButton()
    private let musicNavButton = StyledPillButton()
    private let focusClock = StyledPillButton()
    private let backRoomButton = StyledPillButton()
    private let settingsNavButton = StyledPillButton()

    private var swipe = CGPoint.zero
    private var swipeConsumed = false

    init(metrics: NotchMetrics, artwork: RoomArtwork, focusView: FocusView,
         todoView: TodoView, remindersView: RemindersView, settingsView: SettingsView) {
        self.metrics = metrics
        self.look = metrics.look(for: .closed)
        self.roomView = RoomCanvas(metrics: metrics, artwork: artwork)
        self.roomView.theme = .darkNotch
        self.focusView = focusView
        self.todoView = todoView
        self.remindersView = remindersView
        self.settingsView = settingsView
        settingsView.configureRoomPreviews(artwork)
        self.collapsedOverlay = CollapsedNotchOverlay(headImage: artwork.head)
        super.init(frame: CGRect(origin: .zero, size: metrics.openSize))

        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.mask = maskLayer
        autoresizingMask = [.width, .height]

        collapsedOverlay.onClick = { [weak self] in self?.onHeaderClick?() }
        addSubview(collapsedOverlay)

        expandedHost.wantsLayer = true
        addSubview(expandedHost)

        // Room fills the entire expanded notch (wall extends behind the top wings).
        roomView.wantsLayer = true
        expandedHost.addSubview(roomView)

        contentHost.wantsLayer = true
        contentHost.clipsToBounds = true
        expandedHost.addSubview(contentHost)

        for view in [focusView, todoView, remindersView, musicView, settingsView] {
            view.wantsLayer = true
            view.isHidden = true
            contentHost.addSubview(view)
        }

        // Camera cutout pill stays on top of backgrounds so physical/virtual notch looks authentic.
        expandedHost.addSubview(cameraCutout)

        // Clickable top bar behind nav buttons collapses/toggles the notch.
        headerButton.setAccessibilityLabel(tr("展开或收起奶蛙小屋", "Open or close Naifrog's room"))
        headerButton.target = self
        headerButton.action = #selector(toggleHeader)
        expandedHost.addSubview(headerButton)

        // Top-left icon 1: Focus Timer
        focusNavButton.iconKind = .clock
        focusNavButton.cornerRadius = 7
        focusNavButton.toolTip = tr("专注时长", "Focus Timer")
        focusNavButton.onClick = { [weak self] in
            guard let self else { return }
            self.onSelectPage?(self.activePage == .focus ? .room : .focus)
        }
        expandedHost.addSubview(focusNavButton)

        // Top-left icon 2: To-Do List
        todoNavButton.iconKind = .todo
        todoNavButton.cornerRadius = 7
        todoNavButton.toolTip = tr("待办清单与日历", "Tasks and Calendar")
        todoNavButton.onClick = { [weak self] in
            guard let self else { return }
            self.onSelectPage?(self.activePage == .todo ? .room : .todo)
        }
        expandedHost.addSubview(todoNavButton)

        // Top-left icon 3: Event Reminders (Water & Exercise)
        remindersNavButton.iconKind = .bell
        remindersNavButton.cornerRadius = 7
        remindersNavButton.toolTip = tr("事件提醒（喝水 / 运动）", "Water and exercise reminders")
        remindersNavButton.onClick = { [weak self] in
            guard let self else { return }
            self.onSelectPage?(self.activePage == .reminders ? .room : .reminders)
        }
        expandedHost.addSubview(remindersNavButton)

        musicNavButton.iconKind = .music
        musicNavButton.toolTip = tr("音乐控制", "Music Controls")
        musicNavButton.setAccessibilityLabel(tr("音乐控制", "Music Controls"))
        musicNavButton.onClick = { [weak self] in
            guard let self else { return }
            self.onSelectPage?(self.activePage == .music ? .room : .music)
        }
        expandedHost.addSubview(musicNavButton)

        // Top-right: Return to Room (visible on sub-pages) + Settings gear (always visible)
        focusClock.isHidden = true
        focusClock.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)
        focusClock.cornerRadius = 7
        focusClock.bgColor = PaperAppearance.yellow
        focusClock.textColor = PaperAppearance.ink
        focusClock.borderColor = .clear
        focusClock.onClick = { [weak self] in self?.onSelectPage?(.focus) }
        expandedHost.addSubview(focusClock)

        backRoomButton.iconKind = .backChevron
        backRoomButton.titleText = tr("小屋", "Room")
        backRoomButton.font = .systemFont(ofSize: 10.5, weight: .semibold)
        backRoomButton.cornerRadius = 7
        backRoomButton.toolTip = tr("返回奶蛙小屋", "Back to Naifrog's room")
        backRoomButton.onClick = { [weak self] in self?.onSelectPage?(.room) }
        expandedHost.addSubview(backRoomButton)

        settingsNavButton.iconKind = .gear
        settingsNavButton.cornerRadius = 7
        settingsNavButton.toolTip = tr("设置", "Settings")
        settingsNavButton.onClick = { [weak self] in
            guard let self else { return }
            self.onSelectPage?(self.activePage == .settings ? .room : .settings)
        }
        expandedHost.addSubview(settingsNavButton)

        updateChromeStyle()
        updatePageVisibility(animated: false)
        updateAppearanceForLook()
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var notchRect: CGRect {
        CGRect(x: bounds.midX - look.size.width / 2, y: 0,
               width: look.size.width, height: look.size.height)
    }

    func containsScreenPoint(_ point: CGPoint) -> Bool {
        if metrics.hidesCollapsedBar && look.roomAlpha <= 0.01 { return false }
        return outline(in: notchRect).contains(CGPoint(x: point.x - metrics.panelFrame.minX,
                                                       y: metrics.panelFrame.maxY - point.y))
    }

    override func layout() {
        super.layout()
        collapsedOverlay.frame = bounds
        expandedHost.frame = bounds
        roomView.frame = bounds

        let topH = metrics.camera.height
        let inset = metrics.look(for: .open).topRadius
        contentHost.frame = CGRect(x: inset, y: topH, width: max(0, bounds.width - 2 * inset),
                                   height: max(0, bounds.height - topH))
        for view in [focusView, todoView, remindersView, musicView, settingsView] {
            view.frame = contentHost.bounds
        }

        cameraCutout.frame = CGRect(x: bounds.midX - metrics.camera.width / 2, y: -10,
                                    width: metrics.camera.width, height: topH + 10)
        headerButton.frame = CGRect(x: 0, y: 0, width: bounds.width, height: topH + 2)

        let btnH: CGFloat = min(22, max(18, topH - 8))
        let btnY = (topH - btnH) / 2
        let leftStart = inset + 10
        let grouped = activePage != .room && !theme.palette.isDark
        let available = cameraCutout.frame.minX - leftStart - 5
        let step = min(grouped ? 27 : 31, floor((available + 1) / 4))
        for (index, button) in [focusNavButton, todoNavButton, remindersNavButton, musicNavButton].enumerated() {
            button.frame = CGRect(x: leftStart + CGFloat(index) * step, y: btnY,
                                  width: max(1, min(26, step - 1)), height: btnH)
        }

        let rightEnd = bounds.width - inset - 10
        settingsNavButton.frame = CGRect(x: rightEnd - 26, y: btnY, width: 26, height: btnH)
        backRoomButton.frame = CGRect(x: settingsNavButton.frame.minX - (grouped ? 49 : 54), y: btnY, width: 48, height: btnH)
        let availableClockWidth = min(66, max(0, settingsNavButton.frame.minX - cameraCutout.frame.maxX - 12))
        focusClock.frame = CGRect(x:settingsNavButton.frame.minX - availableClockWidth - 6,
                                  y:btnY, width:availableClockWidth, height:btnH)
        updateClockVisibility()
        expandedHost.navGroups = grouped ? [
            focusNavButton.frame.union(musicNavButton.frame).insetBy(dx: -2, dy: -2),
            backRoomButton.frame.union(settingsNavButton.frame).insetBy(dx: -2, dy: -2)
        ] : []

        updateMask()
        syncCollapsedOverlayGeometry()
    }

    override func scrollWheel(with event: NSEvent) {
        // Allow sub-pages (Focus dial / To-Do scroll view) to handle scrolling cleanly; swipe up on Room/Settings closes.
        guard look.roomAlpha > 0, activePage == .room || activePage == .settings,
              event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty else {
            super.scrollWheel(with: event)
            return
        }
        if event.phase.contains(.began) {
            swipe = .zero
            swipeConsumed = false
        }
        guard event.phase.contains(.began) || event.phase.contains(.changed), !swipeConsumed else { return }
        swipe.x += event.scrollingDeltaX
        swipe.y += event.isDirectionInvertedFromDevice ? -event.scrollingDeltaY : event.scrollingDeltaY
        if swipe.y >= 22 && swipe.y > abs(swipe.x) * 1.5 {
            swipeConsumed = true
            onCloseSwipe?()
        }
    }

    @objc private func toggleHeader() { onHeaderClick?() }

    private func updateAppearanceForLook() {
        updateMask()
        syncCollapsedOverlayGeometry()

        let isCollapsed = look.roomAlpha <= 0.01
        let hideBar = metrics.hidesCollapsedBar && isCollapsed
        collapsedOverlay.isHidden = !isCollapsed || hideBar
        collapsedOverlay.musicHead.collapsed = isCollapsed && !hideBar && !frogAway
        expandedHost.isHidden = isCollapsed
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        expandedHost.layer?.opacity = Float(look.roomAlpha)
        CATransaction.commit()

        roomView.isInteractive = look.roomAlpha >= 1 && activePage == .room
        let showNav = look.roomAlpha >= 0.99
        expandedHost.showsNavGroups = showNav
        focusNavButton.isHidden = !showNav
        todoNavButton.isHidden = !showNav
        remindersNavButton.isHidden = !showNav
        musicNavButton.isHidden = !showNav
        musicView.visible = showNav && activePage == .music
        settingsNavButton.isHidden = !showNav
        updateClockVisibility()
        backRoomButton.isHidden = !showNav || activePage == .room
    }

    private func syncCollapsedOverlayGeometry() {
        collapsedOverlay.metrics = metrics
        collapsedOverlay.notchRect = notchRect
        let side = min(29, metrics.camera.height - 2)
        let center = bounds.midX - (metrics.camera.width + NotchMetrics.wingWidth) / 2
        collapsedOverlay.musicHead.frame = CGRect(x:center - side/2, y:(metrics.camera.height-side)/2, width:side, height:side)
        collapsedOverlay.focusActive = collapsedFocusActive
        collapsedOverlay.focusFraction = collapsedFocusFraction
        collapsedOverlay.focusText = collapsedFocusText
        collapsedOverlay.focusPaused = collapsedFocusPaused
        collapsedOverlay.focusOvertime = collapsedFocusOvertime
        collapsedOverlay.needsDisplay = true
    }

    func updateMusic(_ track: MusicTrack?, hint: String? = nil) {
        let state = track?.playing
        if roomView.musicState != state {
            roomView.musicState = state
            if activePage == .room { updateChromeStyle() }
        }
        musicView.update(track, hint: hint)
        collapsedOverlay.musicHead.setState(state)
        collapsedOverlay.needsDisplay = true
    }

    func refreshMusicMotion() {
        musicView.refreshMotion()
        collapsedOverlay.musicHead.refreshMotion()
    }

    private func updateClockVisibility() {
        focusClock.isHidden = !collapsedFocusActive || activePage != .room || look.roomAlpha < 0.99 || focusClock.frame.width < 48
    }

    func refreshCollapsedFocusIndicator() {
        let clock = focusView.timerText
        if focusClock.titleText != clock {
            focusClock.titleText = clock
            focusNavButton.toolTip = collapsedFocusActive ? tr("计时 · ", "Timer · ") + clock : tr("专注时长", "Focus Timer")
        }
        updateClockVisibility()
        syncCollapsedOverlayGeometry()
    }

    private func updatePageVisibility(animated: Bool) {
        let onRoom = activePage == .room
        roomView.isHidden = !onRoom
        roomView.isInteractive = onRoom && look.roomAlpha >= 1
        contentHost.isHidden = onRoom
        focusView.isHidden = activePage != .focus
        todoView.isHidden = activePage != .todo
        remindersView.isHidden = activePage != .reminders
        musicView.isHidden = activePage != .music
        musicView.visible = look.roomAlpha >= 0.99 && activePage == .music
        settingsView.isHidden = activePage != .settings
        updateClockVisibility()
        backRoomButton.isHidden = onRoom || look.roomAlpha < 0.99

        if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let transition = CATransition()
            transition.type = .fade
            transition.duration = 0.16
            expandedHost.layer?.add(transition, forKey: "pageFade")
        }
    }

    private func updateChromeStyle() {
        let p = theme.palette
        expandedHost.drawsChromeBackdrop = (activePage != .room)
        expandedHost.topBarHeight = metrics.camera.height
        expandedHost.topBarColor = p.topBarBG
        expandedHost.topBarDividerColor = p.topBarDivider
        expandedHost.canvasColor = p.canvasBG
        expandedHost.drawsPaper = !p.isDark
        expandedHost.needsDisplay = true
        needsLayout = true

        let grouped = activePage != .room && !p.isDark
        for button in [focusNavButton, todoNavButton, remindersNavButton, musicNavButton, settingsNavButton, backRoomButton] {
            button.cornerRadius = grouped ? 0 : 7
            button.borderWidth = grouped ? 0 : 1
        }

        if activePage == .room {
            for btn in [focusNavButton, todoNavButton, remindersNavButton, musicNavButton, settingsNavButton] {
                btn.bgColor = p.isDark ? p.topBarButtonBG : .hex(0xF0EDE5)
                btn.hoverBGColor = p.isDark ? p.cardHoverBG : .hex(0xE8DFD1)
                btn.borderColor = .clear
                btn.textColor = p.isDark ? p.topBarButtonText : PaperAppearance.ink
            }
            if collapsedFocusActive {
                focusNavButton.bgColor = PaperAppearance.yellow
                focusNavButton.textColor = PaperAppearance.ink
                focusNavButton.hoverBGColor = .hex(0xEDC349)
            }
            if roomView.isMusicPlaying {
                musicNavButton.bgColor = PaperAppearance.yellow
                musicNavButton.textColor = PaperAppearance.ink
                musicNavButton.hoverBGColor = .hex(0xEDC349)
            }
            if hasActiveReminders {
                remindersNavButton.bgColor = PaperAppearance.yellow
                remindersNavButton.textColor = PaperAppearance.ink
                remindersNavButton.hoverBGColor = .hex(0xEDC349)
            }
        } else {
            focusNavButton.bgColor = activePage == .focus ? p.topBarActiveFocusBG : p.topBarButtonBG
            focusNavButton.hoverBGColor = activePage == .focus ? p.topBarActiveFocusBG : nil
            focusNavButton.borderColor = activePage == .focus ? p.topBarActiveFocusBorder : p.topBarButtonBorder
            focusNavButton.textColor = activePage == .focus ? p.topBarActiveFocusText : p.topBarButtonText

            todoNavButton.bgColor = activePage == .todo ? p.topBarActiveTodoBG : p.topBarButtonBG
            todoNavButton.hoverBGColor = activePage == .todo ? p.topBarActiveTodoBG : nil
            todoNavButton.borderColor = activePage == .todo ? p.topBarActiveTodoBorder : p.topBarButtonBorder
            todoNavButton.textColor = activePage == .todo ? p.topBarActiveTodoText : p.topBarButtonText

            let reminderActiveBG = p.isDark ? NSColor.hex(0x5DA9D6, alpha: 0.18) : p.topBarActiveFocusBG
            let reminderActiveBorder = p.isDark ? NSColor.hex(0x5DA9D6, alpha: 0.48) : p.topBarActiveFocusBorder
            let reminderActiveText = p.isDark ? NSColor.hex(0x8AC9ED) : p.topBarActiveFocusText
            remindersNavButton.bgColor = activePage == .reminders ? reminderActiveBG : p.topBarButtonBG
            remindersNavButton.hoverBGColor = activePage == .reminders ? reminderActiveBG : nil
            remindersNavButton.borderColor = activePage == .reminders ? reminderActiveBorder : p.topBarButtonBorder
            remindersNavButton.textColor = activePage == .reminders ? reminderActiveText : p.topBarButtonText

            musicNavButton.bgColor = activePage == .music ? p.topBarActiveFocusBG : p.topBarButtonBG
            musicNavButton.hoverBGColor = activePage == .music ? p.topBarActiveFocusBG : nil
            musicNavButton.borderColor = activePage == .music ? p.topBarActiveFocusBorder : p.topBarButtonBorder
            musicNavButton.textColor = activePage == .music ? p.topBarActiveFocusText : p.topBarButtonText

            settingsNavButton.bgColor = activePage == .settings ? p.topBarActiveFocusBG : p.topBarButtonBG
            settingsNavButton.hoverBGColor = activePage == .settings ? p.topBarActiveFocusBG : nil
            settingsNavButton.borderColor = activePage == .settings ? p.topBarActiveFocusBorder : p.topBarButtonBorder
            settingsNavButton.textColor = activePage == .settings ? p.topBarActiveFocusText : p.topBarButtonText

            backRoomButton.bgColor = p.topBarButtonBG
            backRoomButton.hoverBGColor = nil
            backRoomButton.borderColor = p.topBarButtonBorder
            backRoomButton.textColor = p.topBarButtonText
        }

        // Keep outer backing aligned with active page canvas to prevent edge flicker.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if look.roomAlpha <= 0.01 {
            layer?.backgroundColor = metrics.hidesCollapsedBar ? NSColor.clear.cgColor : NSColor.black.cgColor
        } else if activePage == .room {
            layer?.backgroundColor = (theme == .darkNotch ? theme.palette.canvasBG : PaperAppearance.background).cgColor
        } else {
            layer?.backgroundColor = p.canvasBG.cgColor
        }
        CATransaction.commit()
    }

    private func updateMask() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        maskLayer.frame = bounds
        maskLayer.path = outlineCGPath(in: notchRect)
        if look.roomAlpha <= 0.01 {
            layer?.backgroundColor = metrics.hidesCollapsedBar ? NSColor.clear.cgColor : NSColor.black.cgColor
        } else if activePage == .room {
            layer?.backgroundColor = (theme == .darkNotch ? theme.palette.canvasBG : PaperAppearance.background).cgColor
        } else {
            layer?.backgroundColor = theme.palette.canvasBG.cgColor
        }
        CATransaction.commit()
    }

    private func outline(in rect: CGRect) -> NSBezierPath {
        let left = rect.minX
        let right = rect.maxX
        let bottom = rect.maxY
        let topRadius = min(look.topRadius, rect.width / 4, rect.height / 4)
        let bottomRadius = min(look.bottomRadius, rect.width / 4, rect.height / 2)
        let path = NSBezierPath()
        path.move(to: CGPoint(x: left, y: 0))
        path.line(to: CGPoint(x: right, y: 0))
        path.curve(to: CGPoint(x: right - topRadius, y: topRadius),
                   controlPoint1: CGPoint(x: right - topRadius, y: 0),
                   controlPoint2: CGPoint(x: right - topRadius, y: topRadius * 0.45))
        path.line(to: CGPoint(x: right - topRadius, y: bottom - bottomRadius))
        path.curve(to: CGPoint(x: right - topRadius - bottomRadius, y: bottom),
                   controlPoint1: CGPoint(x: right - topRadius, y: bottom - bottomRadius * 0.3),
                   controlPoint2: CGPoint(x: right - topRadius - bottomRadius * 0.3, y: bottom))
        path.line(to: CGPoint(x: left + topRadius + bottomRadius, y: bottom))
        path.curve(to: CGPoint(x: left + topRadius, y: bottom - bottomRadius),
                   controlPoint1: CGPoint(x: left + topRadius + bottomRadius * 0.3, y: bottom),
                   controlPoint2: CGPoint(x: left + topRadius, y: bottom - bottomRadius * 0.3))
        path.line(to: CGPoint(x: left + topRadius, y: topRadius))
        path.curve(to: CGPoint(x: left, y: 0),
                   controlPoint1: CGPoint(x: left + topRadius, y: topRadius * 0.45),
                   controlPoint2: CGPoint(x: left + topRadius, y: 0))
        path.close()
        return path
    }

    private func outlineCGPath(in rect: CGRect) -> CGPath {
        let left = rect.minX
        let right = rect.maxX
        let bottom = rect.maxY
        let topRadius = min(look.topRadius, rect.width / 4, rect.height / 4)
        let bottomRadius = min(look.bottomRadius, rect.width / 4, rect.height / 2)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: left, y: 0))
        path.addLine(to: CGPoint(x: right, y: 0))
        path.addCurve(to: CGPoint(x: right - topRadius, y: topRadius),
                      control1: CGPoint(x: right - topRadius, y: 0),
                      control2: CGPoint(x: right - topRadius, y: topRadius * 0.45))
        path.addLine(to: CGPoint(x: right - topRadius, y: bottom - bottomRadius))
        path.addCurve(to: CGPoint(x: right - topRadius - bottomRadius, y: bottom),
                      control1: CGPoint(x: right - topRadius, y: bottom - bottomRadius * 0.3),
                      control2: CGPoint(x: right - topRadius - bottomRadius * 0.3, y: bottom))
        path.addLine(to: CGPoint(x: left + topRadius + bottomRadius, y: bottom))
        path.addCurve(to: CGPoint(x: left + topRadius, y: bottom - bottomRadius),
                      control1: CGPoint(x: left + topRadius + bottomRadius * 0.3, y: bottom),
                      control2: CGPoint(x: left + topRadius, y: bottom - bottomRadius * 0.3))
        path.addLine(to: CGPoint(x: left + topRadius, y: topRadius))
        path.addCurve(to: CGPoint(x: left, y: 0),
                      control1: CGPoint(x: left + topRadius, y: topRadius * 0.45),
                      control2: CGPoint(x: left + topRadius, y: 0))
        path.closeSubpath()
        return path
    }
}

private final class ExpandedCanvasView: FlippedView {
    var drawsChromeBackdrop = false
    var drawsPaper = false
    var navGroups: [CGRect] = [] { didSet { if oldValue != navGroups { needsDisplay = true } } }
    var showsNavGroups = false { didSet { if oldValue != showsNavGroups { needsDisplay = true } } }
    var topBarHeight: CGFloat = 34
    var topBarColor: NSColor = .hex(0x161513)
    var topBarDividerColor: NSColor = .clear
    var canvasColor: NSColor = .hex(0x161513)

    override func draw(_ dirtyRect: NSRect) {
        guard drawsChromeBackdrop else { return }
        canvasColor.setFill()
        bounds.fill()
        let topBar = CGRect(x: 0, y: 0, width: bounds.width, height: topBarHeight)
        if drawsPaper {
            PaperAppearance.draw(in: topBar)
        } else {
            topBarColor.setFill()
            topBar.fill()
        }
        if topBarDividerColor.alphaComponent > 0 {
            topBarDividerColor.setFill()
            CGRect(x: 0, y: topBarHeight - 1, width: bounds.width, height: 1).fill()
        }
        if showsNavGroups {
            PaperAppearance.ink.setFill()
            for group in navGroups {
                group.fill()
                group.offsetBy(dx: 1, dy: 1).fill()
            }
        }
    }
}

private final class CameraCutoutView: FlippedView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()
    }
}

/// Draws the collapsed notch bar: left-wing pixel frog head + right-wing Scheme A circular focus progress ring.
private final class CollapsedNotchOverlay: FlippedView {
    var onClick: (() -> Void)?
    var frogAway = false
    let musicHead: MusicHeadView
    private let headImage: NSImage
    var metrics: NotchMetrics?
    var notchRect: CGRect = .zero
    var focusActive = false
    var focusFraction: CGFloat = 0
    var focusText = ""
    var focusPaused = false
    var focusOvertime = false

    init(headImage: NSImage) {
        self.headImage = headImage
        musicHead = MusicHeadView(head: headImage)
        super.init(frame: .zero)
        addSubview(musicHead)
    }

    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard notchRect.insetBy(dx: -4, dy: -4).contains(point) else { return }
        onClick?()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let metrics, let ctx = NSGraphicsContext.current else { return }
        NSColor.black.setFill()
        bounds.fill()

        // Left wing: pixel frog head
        ctx.saveGraphicsState()
        ctx.imageInterpolation = .none
        let height = min(18, max(metrics.camera.height - 8, 1))
        let width = height * headImage.size.width / headImage.size.height
        let cameraLeft = bounds.midX - metrics.camera.width / 2
        let leftCenter = max(notchRect.minX + width / 2 + 4, cameraLeft - NotchMetrics.wingWidth / 2)
        let headRect = CGRect(x: leftCenter - width / 2, y: (metrics.camera.height - height) / 2,
                              width: width, height: height)
        if !frogAway && musicHead.isHidden {
            headImage.draw(in: headRect, from: .zero, operation: .sourceOver, fraction: 1,
                           respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
        }
        ctx.restoreGraphicsState()

        // Right wing (Scheme A): circular outer ring depleting proportionally + centered remaining time
        guard focusActive, !focusText.isEmpty else { return }
        let cg = ctx.cgContext
        cg.saveGState()
        let ringDiameter = min(24, max(metrics.camera.height - 8, 18))
        let radius = ringDiameter / 2 - 1.2
        let cameraRight = bounds.midX + metrics.camera.width / 2
        let rightCenter = min(notchRect.maxX - ringDiameter / 2 - 5, cameraRight + NotchMetrics.wingWidth / 2)
        let center = CGPoint(x: rightCenter, y: metrics.camera.height / 2)

        // Subtle base circle
        cg.setLineWidth(2.0)
        cg.setStrokeColor(NSColor.white.withAlphaComponent(0.18).cgColor)
        cg.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
        cg.strokePath()

        // Proportional butter-yellow outer ring sweeping clockwise from 12 o'clock (in flipped coords, -pi/2 is 12 o'clock)
        let clamped = max(0, min(1, focusFraction))
        if clamped > 0.001 {
            let strokeColor: NSColor
            if focusPaused {
                strokeColor = NSColor.hex(0xF4C858, alpha: 0.45)
            } else if focusOvertime {
                strokeColor = NSColor.hex(0x9BD0BE)
            } else {
                strokeColor = NSColor.hex(0xF4C858)
            }
            cg.setLineWidth(2.1)
            cg.setLineCap(.round)
            cg.setStrokeColor(strokeColor.cgColor)
            let startAngle = -CGFloat.pi / 2
            let endAngle = startAngle + clamped * .pi * 2
            cg.addArc(center: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: false)
            cg.strokePath()
        }

        // Centered remaining time text ("18m" / "58s" / "+2m")
        let fontSize: CGFloat = min(8.2, (ringDiameter - 5) / (CGFloat(focusText.count) * 0.63))
        let textColor = focusPaused ? NSColor.hex(0xF5EFE0, alpha: 0.6) : NSColor.hex(0xF7F1E3)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .bold),
            .foregroundColor: textColor
        ]
        let size = (focusText as NSString).size(withAttributes: attrs)
        let textRect = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2 - 0.3,
                              width: size.width + 1, height: size.height)
        (focusText as NSString).draw(in: textRect, withAttributes: attrs)
        cg.restoreGState()
    }
}

#if WINDOWS_ART
extension NotchContainerView {
    var exportHeader: NSView { expandedHost }
    var exportNavigation: [String:NSView] {
        ["focus":focusNavButton, "tasks":todoNavButton, "reminders":remindersNavButton,
         "music":musicNavButton, "home":backRoomButton, "settings":settingsNavButton, "clock":focusClock]
    }
}
#endif
