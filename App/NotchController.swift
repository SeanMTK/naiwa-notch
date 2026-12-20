import AppKit

private final class NotchPanel: NSPanel {
    var allowsKeyInput = false
    override var canBecomeKey: Bool { allowsKeyInput }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class NotchController: NSObject {
    private let panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                   backing: .buffered, defer: false)
    private let container: NotchContainerView
    let focusTimer = FocusTimer()
    let todoStore = TodoStore()
    let calendarBridge = CalendarBridge()
    let reminderManager = ReminderManager()

    private var screen: NSScreen
    private var monitors: [Any] = []
    private var pointerInside = false
    private var isEditingText = false
    private var activePopoverFrame: CGRect?
    private var dwell: DispatchWorkItem?
    private var animation: Timer?
    private var drinkTimer: Timer?
    private var exerciseTimer: Timer?
    private var sleepTimer: Timer?
    private var sleepStage: BedtimeSleep.Stage?
    private var sleepStageStartUptime: TimeInterval = 0
    private var sleepClockStartUptime: TimeInterval = 0
    private var sleepWakeStartClock: TimeInterval?
    private var sleepAutoWakeAfterDemo = true
    private var sleepGapUnits: CGFloat = 146
    private var celebrationTimer: Timer?
    private var reminderConfirmationTimer: Timer?
    private var pendingReminderKind: ReminderKind?
    private var activeConfirmationKind: ReminderKind?
    private var confirmationStartUptime: TimeInterval = 0
    private var confirmationDismissStartUptime: TimeInterval?
    private(set) var phase: NotchPhase = .closed

    var onStateChange: (() -> Void)?

    var appTheme: AppTheme {
        didSet {
            appTheme.save()
            applyTheme()
            onStateChange?()
        }
    }

    var opensOnHover: Bool {
        didSet {
            guard phase != .open else { return }
            cancelDwell()
            if opensOnHover && pointerInside { scheduleOpen() }
        }
    }

    var pinned = false {
        didSet {
            syncSettingsView()
            onStateChange?()
            guard phase == .open else { return }
            cancelDwell()
            if !pinned && !pointerInside && !isEditingText { scheduleClose() }
        }
    }

    var roomSize: RoomSize {
        didSet { updatePlacement() }
    }

    init(screen: NSScreen, artwork: RoomArtwork, roomSize: RoomSize, opensOnHover: Bool) {
        self.screen = screen
        self.roomSize = roomSize
        self.opensOnHover = opensOnHover
        self.appTheme = AppTheme.load()

        let focusView = FocusView(timer: focusTimer, todoStore: todoStore, frogImage: artwork.fullFrog)
        let todoView = TodoView(todoStore: todoStore, calendarBridge: calendarBridge, frogImage: artwork.fullFrog)
        let remindersView = RemindersView(manager: reminderManager)
        let settingsView = SettingsView()
        let metrics = NotchMetrics(screen: screen, roomSize: roomSize)
        self.container = NotchContainerView(metrics: metrics, artwork: artwork,
                                            focusView: focusView, todoView: todoView,
                                            remindersView: remindersView, settingsView: settingsView)
        super.init()

        wireCallbacks()
        applyTheme()
        syncFocusUI()
        syncSettingsView()

        panel.contentView = container
        panel.title = "奶蛙小屋"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.acceptsMouseMovedEvents = true
        panel.ignoresMouseEvents = true
        updatePlacement()
    }

    private func wireCallbacks() {
        container.onHeaderClick = { [weak self] in self?.toggleRoom() }
        container.onCloseSwipe = { [weak self] in self?.closeRoom() }
        container.onSelectPage = { [weak self] page in self?.selectPage(page) }
        container.roomView.onDrink = { [weak self] in self?.startDrinking() }
        container.roomView.onExercise = { [weak self] in self?.startExerciseAction() }
        container.roomView.onBedClick = { [weak self] in self?.handleBedClick() }
        container.roomView.onConfirmReminder = { [weak self] in self?.confirmPendingReminder() }

        let requestTextFocus: () -> Void = { [weak self] in self?.enableTextInputFocus() }
        let editingChanged: (Bool) -> Void = { [weak self] editing in self?.setEditingText(editing) }

        container.focusView.onRequestTextFocus = requestTextFocus
        container.focusView.onEditingChanged = editingChanged
        container.focusView.onCompleteLinkedTodo = { [weak self] todoID in
            guard let self else { return }
            self.todoStore.markCompleted(id: todoID)
            self.selectPage(.todo)
            self.container.todoView.animateCompletion(for: todoID)
        }

        container.todoView.onRequestTextFocus = requestTextFocus
        container.todoView.onEditingChanged = editingChanged
        container.todoView.onPopoverFrameChanged = { [weak self] frame in
            self?.activePopoverFrame = frame
            if frame != nil {
                self?.cancelDwell()
            } else if let self, self.phase == .open, !self.pointerInside, !self.pinned, !self.isEditingText {
                self.scheduleClose()
            }
        }
        container.todoView.onFocusTodo = { [weak self] item in
            guard let self else { return }
            self.focusTimer.bindTodo(id: item.id, title: item.title)
            self.selectPage(.focus)
        }

        container.remindersView.onRequestTextFocus = requestTextFocus
        container.remindersView.onEditingChanged = editingChanged
        container.remindersView.onPreviewReminder = { [weak self] kind in
            self?.triggerReminderAction(kind)
        }

        container.settingsView.onThemeSelected = { [weak self] theme in
            self?.appTheme = theme
        }
        container.settingsView.onToggleOvertimeFlow = { [weak self] enabled in
            self?.focusTimer.allowOvertimeFlow = enabled
        }
        container.settingsView.onTogglePin = { [weak self] isPinned in
            self?.pinned = isPinned
        }
        container.settingsView.onSelectCalendarAction = { [weak self] in
            guard let self else { return }
            switch self.calendarBridge.authState {
            case .authorized:
                self.calendarBridge.cyclePreferredCalendar()
            case .notDetermined:
                self.calendarBridge.requestAccess()
            case .denied:
                self.calendarBridge.openSystemCalendarPrivacySettings()
            }
        }

        focusTimer.onChange = { [weak self] in
            self?.syncFocusUI()
            self?.syncSettingsView()
        }
        focusTimer.onLifecycleEvent = { [weak self] event in
            self?.handleFocusLifecycle(event)
        }

        todoStore.onChange = { [weak self] in
            self?.container.todoView.reload()
            self?.container.focusView.reload()
        }

        calendarBridge.onChange = { [weak self] in
            self?.container.todoView.reload()
            self?.syncSettingsView()
        }

        reminderManager.onChange = { [weak self] in
            guard let self else { return }
            self.container.remindersView.reload()
            self.container.hasActiveReminders = self.reminderManager.hasAnyEnabled
        }
        reminderManager.onReminderTriggered = { [weak self] kind in
            self?.handleScheduledReminder(kind)
        }
        container.hasActiveReminders = reminderManager.hasAnyEnabled
    }

    static func preferredScreen() -> NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens.first
    }

    func start() {
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        let watched = moves.union(clicks)
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: watched, handler: { [weak self] event in
            self?.handlePointerEvent(event)
            return event
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: watched, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handlePointerEvent(event) }
        }) { monitors.append(monitor) }
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification,
                                               object: nil)
        panel.orderFrontRegardless()
        pointerMoved(to: NSEvent.mouseLocation)
    }

    func stop() {
        cancelDwell()
        pendingReminderKind = nil
        stopDrinking()
        stopExercise()
        stopBedtimeSleep()
        stopReminderConfirmation()
        stopCelebration()
        focusTimer.stop()
        reminderManager.stop()
        container.todoView.dismissPickers()
        animation?.invalidate()
        animation = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        NotificationCenter.default.removeObserver(self)
        panel.orderOut(nil)
    }

    func toggleRoom() {
        if phase == .open { closeRoom() }
        else { transition(to: .open) }
    }

    func openPage(_ page: NotchPage) {
        selectPage(page)
        if phase != .open {
            transition(to: .open)
        }
    }

    func selectPage(_ page: NotchPage) {
        if page != container.activePage {
            endTextEditing()
            container.todoView.dismissPickers()
            container.activePage = page
            if page == .todo {
                calendarBridge.refreshAuthorizationAndEvents()
            } else if page == .reminders {
                container.remindersView.reload()
            } else if page == .settings {
                calendarBridge.refreshAuthorizationAndEvents()
                syncSettingsView()
            } else if page == .focus {
                container.focusView.reload()
            }
        }
    }

    func closeRoom(force: Bool = false) {
        if !force && isReminderLockedOpen {
            selectPage(.room)
            return
        }
        endTextEditing()
        container.todoView.dismissPickers()
        pendingReminderKind = nil
        stopDrinking()
        stopExercise()
        stopBedtimeSleep()
        stopReminderConfirmation()
        stopCelebration()
        transition(to: .closed)
    }

    // MARK: - Text Focus & Input Safety

    private func enableTextInputFocus() {
        panel.allowsKeyInput = true
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    private func setEditingText(_ editing: Bool) {
        isEditingText = editing
        if editing {
            cancelDwell()
        } else {
            panel.allowsKeyInput = false
            if phase == .open && !pointerInside && !pinned && !hasActiveRoomAction {
                scheduleClose()
            }
        }
    }

    private func endTextEditing() {
        if isEditingText {
            isEditingText = false
            panel.makeFirstResponder(nil)
            panel.allowsKeyInput = false
        }
    }

    // MARK: - Focus & Frog Interactions

    private func syncFocusUI() {
        container.focusView.reload()
        container.collapsedFocusActive = focusTimer.state.isActive
        container.collapsedFocusFraction = focusTimer.remainingFraction
        container.collapsedFocusText = focusTimer.notchRingText
        container.collapsedFocusPaused = focusTimer.state.isPaused
        container.collapsedFocusOvertime = focusTimer.state.isOvertime
        container.refreshCollapsedFocusIndicator()
    }

    private func applyTheme() {
        container.theme = appTheme
        container.focusView.applyTheme(appTheme)
        container.todoView.applyTheme(appTheme)
        container.remindersView.applyTheme(appTheme)
        syncSettingsView()
    }

    private func syncSettingsView() {
        container.settingsView.update(
            theme: appTheme,
            allowOvertimeFlow: focusTimer.allowOvertimeFlow,
            pinned: pinned,
            calendarAuth: calendarBridge.authState,
            selectedCalendar: calendarBridge.selectedWritableCalendar,
            calendarCount: calendarBridge.writableCalendars.count
        )
    }

    private func handleFocusLifecycle(_ event: FocusLifecycleEvent) {
        switch event {
        case .started:
            break
        case .completed(let duration, _, _):
            let mins = max(1, Int(round(duration / 60)))
            // Core reserved trigger: auto-expand notch, return to room, and play frog celebration!
            selectPage(.room)
            if phase != .open {
                transition(to: .open)
            }
            startFocusCelebration(label: "专注 \(mins) 分钟完成 ✦")
        case .cancelled:
            break
        }
    }

    private func startFocusCelebration(label: String) {
        stopCelebration()
        cancelDwell()
        let start = ProcessInfo.processInfo.systemUptime
        container.roomView.focusCelebration = FocusCelebrationState(time: 0, label: label)
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                if elapsed < FocusCelebrationState.duration {
                    self.container.roomView.focusCelebration = FocusCelebrationState(time: elapsed, label: label)
                } else {
                    self.stopCelebration()
                    if !self.pointerInside && !self.pinned && !self.isEditingText && !self.hasActiveRoomAction {
                        self.scheduleClose()
                    }
                }
            }
        }
        celebrationTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func stopCelebration() {
        celebrationTimer?.invalidate()
        celebrationTimer = nil
        container.roomView.focusCelebration = nil
    }

    // MARK: - Scheduled Reminders (Water & Exercise)

    private func handleScheduledReminder(_ kind: ReminderKind) {
        // Don't abruptly steal focus while user is typing, using a date picker, or in another active room action.
        if isEditingText || activePopoverFrame != nil || hasActiveRoomAction {
            reminderManager.deferTrigger(for: kind, by: 10)
            return
        }
        triggerReminderAction(kind)
    }

    /// Unified room action dispatcher for reminders: expands notch, plays the corresponding frog action,
    /// and upon returning to the chair enters the side-glance + clickable confirmation bubble state.
    func triggerReminderAction(_ kind: ReminderKind) {
        NSSound(named: "Tink")?.play()
        stopDrinking()
        stopExercise()
        stopBedtimeSleep()
        stopReminderConfirmation()
        pendingReminderKind = kind
        selectPage(.room)
        if phase != .open {
            transition(to: .open)
        }
        switch kind {
        case .water:
            startDrinking(forceWhenOpening: true)
        case .exercise:
            startExerciseAction(forceWhenOpening: true)
        }
    }

    private func startReminderConfirmation(for kind: ReminderKind) {
        stopReminderConfirmation()
        cancelDwell()
        activeConfirmationKind = kind
        confirmationStartUptime = ProcessInfo.processInfo.systemUptime
        confirmationDismissStartUptime = nil
        selectPage(.room)
        if phase != .open {
            transition(to: .open)
        }
        container.roomView.reminderConfirmation = ReminderConfirmationState(
            kind: kind, elapsed: 0, dismissElapsed: nil
        )
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, let activeKind = self.activeConfirmationKind else {
                    timer.invalidate()
                    return
                }
                let now = ProcessInfo.processInfo.systemUptime
                let elapsed = now - self.confirmationStartUptime
                let dismissElapsed = self.confirmationDismissStartUptime.map { now - $0 }
                let state = ReminderConfirmationState(kind: activeKind, elapsed: elapsed, dismissElapsed: dismissElapsed)
                if state.isFinished {
                    self.stopReminderConfirmation()
                    self.pointerInside = self.hitArea.contains(NSEvent.mouseLocation)
                    if !self.hasActiveRoomAction && !self.pointerInside && !self.pinned && !self.isEditingText {
                        self.scheduleClose()
                    }
                } else {
                    self.container.roomView.reminderConfirmation = state
                }
            }
        }
        reminderConfirmationTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func confirmPendingReminder() {
        guard let kind = activeConfirmationKind, confirmationDismissStartUptime == nil else { return }
        NSSound(named: "Pop")?.play()
        reminderManager.resetCountdown(for: kind)
        confirmationDismissStartUptime = ProcessInfo.processInfo.systemUptime
    }

    private func stopReminderConfirmation() {
        reminderConfirmationTimer?.invalidate()
        reminderConfirmationTimer = nil
        activeConfirmationKind = nil
        confirmationDismissStartUptime = nil
        container.roomView.reminderConfirmation = nil
    }

    private var isReminderLockedOpen: Bool {
        pendingReminderKind != nil || (activeConfirmationKind != nil && confirmationDismissStartUptime == nil)
    }

    private func startExerciseAction(forceWhenOpening: Bool = false) {
        guard (phase == .open || forceWhenOpening), container.activePage == .room, exerciseTimer == nil else { return }
        stopDrinking()
        stopBedtimeSleep()
        cancelDwell()
        let start = ProcessInfo.processInfo.systemUptime
        let gap = container.roomView.currentGapUnits
        let initial = DumbbellFly(at: 0, gapUnits: gap)
        let totalDuration = initial.duration
        container.roomView.dumbbellFly = initial
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                if elapsed < totalDuration {
                    self.container.roomView.dumbbellFly = DumbbellFly(at: elapsed, gapUnits: gap)
                } else {
                    self.stopExercise()
                    if let kind = self.pendingReminderKind, kind == .exercise {
                        self.pendingReminderKind = nil
                        self.startReminderConfirmation(for: kind)
                    } else if !self.hasActiveRoomAction && !self.pointerInside && !self.pinned && !self.isEditingText {
                        self.scheduleClose()
                    }
                }
            }
        }
        exerciseTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func stopExercise() {
        exerciseTimer?.invalidate()
        exerciseTimer = nil
        container.roomView.dumbbellFly = nil
    }

    private func handleBedClick() {
        if sleepStage == .sleepLoop {
            wakeFromSleep()
        } else if sleepTimer == nil {
            startBedtimeSleep(stayAsleep: false)
        }
    }

    func startBedtimeSleep(stayAsleep: Bool = false, forceWhenOpening: Bool = false) {
        guard (phase == .open || forceWhenOpening), container.activePage == .room, sleepTimer == nil else { return }
        stopDrinking()
        stopExercise()
        stopReminderConfirmation()
        cancelDwell()

        let now = ProcessInfo.processInfo.systemUptime
        sleepGapUnits = container.roomView.currentGapUnits
        sleepStage = .goToBed
        sleepStageStartUptime = now
        sleepClockStartUptime = now
        sleepWakeStartClock = nil
        sleepAutoWakeAfterDemo = !stayAsleep
        container.roomView.bedtimeSleep = BedtimeSleep(stage: .goToBed, time: 0, gapUnits: sleepGapUnits)

        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, let stage = self.sleepStage else { timer.invalidate(); return }
                let tick = ProcessInfo.processInfo.systemUptime
                let stageElapsed = tick - self.sleepStageStartUptime

                switch stage {
                case .goToBed:
                    let pose = BedtimeSleep(stage: .goToBed, time: stageElapsed, gapUnits: self.sleepGapUnits)
                    if stageElapsed < pose.goToBedDuration {
                        self.container.roomView.bedtimeSleep = pose
                    } else {
                        self.sleepStage = .sleepLoop
                        self.sleepStageStartUptime = tick
                        self.sleepClockStartUptime = tick
                        self.sleepWakeStartClock = nil
                        self.container.roomView.bedtimeSleep = BedtimeSleep(
                            stage: .sleepLoop, time: 0, sleepClock: 0, gapUnits: self.sleepGapUnits
                        )
                    }

                case .sleepLoop:
                    let sleepClock = tick - self.sleepClockStartUptime
                    if self.sleepAutoWakeAfterDemo && stageElapsed >= BedtimeSleep.demoSleepHoldDuration {
                        self.wakeFromSleep()
                    } else {
                        self.container.roomView.bedtimeSleep = BedtimeSleep(
                            stage: .sleepLoop, time: stageElapsed, sleepClock: sleepClock, gapUnits: self.sleepGapUnits
                        )
                    }

                case .wakeUpToChair:
                    let sleepClock = tick - self.sleepClockStartUptime
                    let pose = BedtimeSleep(
                        stage: .wakeUpToChair,
                        time: stageElapsed,
                        sleepClock: sleepClock,
                        wakeStartSleepClock: self.sleepWakeStartClock,
                        gapUnits: self.sleepGapUnits
                    )
                    if stageElapsed < pose.wakeUpDuration {
                        self.container.roomView.bedtimeSleep = pose
                    } else {
                        self.stopBedtimeSleep()
                        if !self.hasActiveRoomAction && !self.pointerInside && !self.pinned && !self.isEditingText {
                            self.scheduleClose()
                        }
                    }
                }
            }
        }
        sleepTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func wakeFromSleep() {
        guard sleepStage == .sleepLoop else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let sleepClock = max(0, now - sleepClockStartUptime)
        sleepWakeStartClock = sleepClock
        sleepStage = .wakeUpToChair
        sleepStageStartUptime = now
        container.roomView.bedtimeSleep = BedtimeSleep(
            stage: .wakeUpToChair,
            time: 0,
            sleepClock: sleepClock,
            wakeStartSleepClock: sleepClock,
            gapUnits: sleepGapUnits
        )
    }

    private func stopBedtimeSleep() {
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepStage = nil
        sleepWakeStartClock = nil
        container.roomView.bedtimeSleep = nil
    }

    private var hasActiveRoomAction: Bool {
        drinkTimer != nil || exerciseTimer != nil || sleepTimer != nil || celebrationTimer != nil
            || reminderConfirmationTimer != nil || pendingReminderKind != nil
    }

    private func startDrinking(forceWhenOpening: Bool = false) {
        guard (phase == .open || forceWhenOpening), container.activePage == .room, drinkTimer == nil else { return }
        stopExercise()
        stopBedtimeSleep()
        cancelDwell()
        let start = ProcessInfo.processInfo.systemUptime
        container.roomView.waterBreak = WaterBreak(at: 0)
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                if elapsed < WaterBreak.duration {
                    self.container.roomView.waterBreak = WaterBreak(at: elapsed)
                } else {
                    self.stopDrinking()
                    if let kind = self.pendingReminderKind, kind == .water {
                        self.pendingReminderKind = nil
                        self.startReminderConfirmation(for: kind)
                    } else if !self.hasActiveRoomAction && !self.pointerInside && !self.pinned && !self.isEditingText {
                        self.scheduleClose()
                    }
                }
            }
        }
        drinkTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func stopDrinking() {
        drinkTimer?.invalidate()
        drinkTimer = nil
        container.roomView.waterBreak = nil
    }

    // MARK: - Pointer & Hover Transitions

    private func handlePointerEvent(_ event: NSEvent) {
        let point = NSEvent.mouseLocation
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            outsideClick(at: point)
        default:
            pointerMoved(to: point)
        }
    }

    func outsideClick(at point: CGPoint) {
        if let pop = activePopoverFrame {
            if pop.insetBy(dx: -4, dy: -4).contains(point) { return }
            container.todoView.dismissPickers()
            if hitArea.contains(point) { return }
        }
        if isReminderLockedOpen { return }
        if phase == .open && !hitArea.contains(point) { closeRoom() }
    }

    func pointerMoved(to point: CGPoint) {
        updateMousePassthrough(at: point)
        let inPopover = activePopoverFrame?.insetBy(dx: -6, dy: -6).contains(point) ?? false
        let inside = hitArea.contains(point) || inPopover
        guard inside != pointerInside else { return }
        pointerInside = inside
        cancelDwell()
        if inside {
            if phase != .open {
                transition(to: .open == phase ? .open : .hovering)
                if opensOnHover { scheduleOpen() }
            }
        } else if phase == .open {
            if !pinned && !isEditingText && activePopoverFrame == nil { scheduleClose() }
        } else {
            transition(to: .closed)
        }
    }

    private var hitArea: CGRect { container.metrics.screenRect(for: phase).insetBy(dx: -4, dy: -4) }

    private func updateMousePassthrough(at point: CGPoint) {
        let ignores = !container.containsScreenPoint(point)
        if panel.ignoresMouseEvents != ignores { panel.ignoresMouseEvents = ignores }
    }

    private func scheduleOpen() {
        setDwell(delay: NotchMetrics.hoverDelay) { [weak self] in
            guard let self, self.pointerInside, self.opensOnHover, self.phase != .open else { return }
            self.transition(to: .open)
        }
    }

    private func scheduleClose() {
        guard !hasActiveRoomAction, !isEditingText, activePopoverFrame == nil else { return }
        setDwell(delay: NotchMetrics.closeDelay) { [weak self] in
            guard let self, !self.pointerInside, !self.pinned, !self.isEditingText,
                  self.activePopoverFrame == nil, self.phase == .open else { return }
            self.closeRoom()
        }
    }

    private func setDwell(delay: TimeInterval, action: @escaping () -> Void) {
        cancelDwell()
        let work = DispatchWorkItem(block: action)
        dwell = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func cancelDwell() {
        dwell?.cancel()
        dwell = nil
    }

    private func transition(to next: NotchPhase) {
        cancelDwell()
        guard phase != next else { return }
        phase = next
        animation?.invalidate()
        let target = container.metrics.look(for: next)
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            container.look = target
            updateMousePassthrough(at: NSEvent.mouseLocation)
            return
        }
        let startLook = container.look
        let startTime = ProcessInfo.processInfo.systemUptime
        let duration = NotchMetrics.motionDuration
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                let progress = min(1, (ProcessInfo.processInfo.systemUptime - startTime) / duration)
                let eased = 1 - pow(1 - progress, 3)
                self.container.look = startLook.toward(target, fraction: eased)
                self.updateMousePassthrough(at: NSEvent.mouseLocation)
                if progress == 1 { timer.invalidate() }
            }
        }
        animation = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    @objc private func screensChanged() {
        guard let updated = Self.preferredScreen() else { return }
        screen = updated
        updatePlacement()
    }

    private func updatePlacement() {
        animation?.invalidate()
        container.metrics = NotchMetrics(screen: screen, roomSize: roomSize)
        container.look = container.metrics.look(for: phase)
        panel.setFrame(container.metrics.panelFrame, display: true)
        pointerMoved(to: NSEvent.mouseLocation)
    }
}
