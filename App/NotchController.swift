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
    private let headImage: NSImage
    private var floatingHeadPanel: FloatingHeadPanel?
    private var nonNotchGuidePanel: NSPanel?
    private let dismissHotKey = AutoDismissHotKeyMonitor()
    private let defaults: UserDefaults
    let focusTimer: FocusTimer
    let todoStore: TodoStore
    let calendarBridge = CalendarBridge()
    let reminderManager: ReminderManager
    let idle: IdleMonitor
    private var stage: StageOverlayPanel?
    private let music = MusicController()
    private var draggingMusic = false
    private let weather: WeatherService
    let rainAmbience: RainAmbienceController
    private let agenda: AgendaScheduler
    private let agendaPicker = FloatingPickerController()
    private var agendaTimer: Timer?
    private var glanceTimer: Timer?
    private var agendaSuspended = false
    private var agendaDismissing = false
    private var agendaIndex = 0
    private var queuedCelebration: String?
    private var agendaStarted = false

    private var screen: NSScreen
    private var monitors: [Any] = []
    private var pointerInside = false
    private var isEditingText = false
    private var isRecordingShortcut = false
    private var autoExpanded = false
    private var lastTextActivity: TimeInterval = 0
    private var activePopoverFrame: CGRect?
    private var dwell: DispatchWorkItem?
    private var animation: Timer?
    private var drinkTimer: Timer?
    private var exerciseTimer: Timer?
    private var sleepTimer: Timer?
    private var sleepWakeTimer: Timer?
    private(set) var sleepStage: BedtimeSleep.Stage?
    private var sleepStageStartUptime: TimeInterval = 0
    private var sleepClockStartUptime: TimeInterval = 0
    private var sleepWakeStartClock: TimeInterval?
    private var sleepDisturbedWake = false
    private var sleepStartedAt: Date?
    private var celebrationRetry: Timer?
    private var sleepGapUnits: CGFloat = 146
    private var celebrationTimer: Timer?
    private var reminderConfirmationTimer: Timer?
    private var pendingReminderKind: ReminderKind?
    private var activeConfirmationKind: ReminderKind?
    private var confirmationStartUptime: TimeInterval = 0
    private var confirmationDismissStartUptime: TimeInterval?
    private(set) var phase: NotchPhase = .closed

    var onStateChange: (() -> Void)?
    var onLanguageSelected: ((AppLanguage) -> Void)?

    var appTheme: AppTheme {
        didSet {
            appTheme.save()
            applyTheme()
            onStateChange?()
        }
    }

    var opensOnHover: Bool {
        didSet {
            UserDefaults.standard.set(opensOnHover, forKey: "opensOnHover")
            syncSettingsView()
            onStateChange?()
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
        didSet {
            UserDefaults.standard.set(roomSize.rawValue, forKey: "roomSize")
            updatePlacement()
            syncSettingsView()
            onStateChange?()
        }
    }

    var nonNotchCollapsedStyle: NonNotchCollapsedStyle {
        didSet {
            nonNotchCollapsedStyle.save()
            updatePlacement()
            syncSettingsView()
            onStateChange?()
        }
    }

    private var nonNotchHeadFraction: CGFloat

    var dismissShortcut: DismissShortcut {
        didSet {
            dismissShortcut.save()
            syncDismissHotKey()
            syncSettingsView()
        }
    }

    init(screen: NSScreen, artwork: RoomArtwork, roomSize: RoomSize, opensOnHover: Bool,
         defaults: UserDefaults = .standard, todoFileURL: URL? = nil) {
        self.defaults = defaults
        self.focusTimer = FocusTimer(defaults: defaults)
        self.todoStore = todoFileURL.map { TodoStore(fileURL: $0) } ?? TodoStore()
        self.reminderManager = ReminderManager(defaults: defaults)
        self.idle = IdleMonitor(defaults: defaults)
        self.weather = WeatherService(defaults: defaults)
        self.rainAmbience = RainAmbienceController(defaults: defaults)
        self.agenda = AgendaScheduler(defaults: defaults)
        self.screen = screen
        self.headImage = artwork.head
        self.roomSize = roomSize
        self.opensOnHover = opensOnHover
        self.appTheme = AppTheme.load()
        self.nonNotchCollapsedStyle = NonNotchCollapsedStyle.load()
        self.nonNotchHeadFraction = NonNotchCollapsedStyle.loadHeadFraction()
        self.dismissShortcut = DismissShortcut.load()

        let focusView = FocusView(timer: focusTimer, todoStore: todoStore, frogImage: artwork.fullFrog)
        let todoView = TodoView(todoStore: todoStore, calendarBridge: calendarBridge, frogImage: artwork.fullFrog)
        let remindersView = RemindersView(manager: reminderManager)
        let settingsView = SettingsView()
        settingsView.configureRoomPreviews(artwork)
        let metrics = NotchMetrics(screen: screen, roomSize: roomSize,
                                   collapsedStyle: nonNotchCollapsedStyle,
                                   headFraction: nonNotchHeadFraction)
        self.container = NotchContainerView(metrics: metrics, artwork: artwork,
                                            focusView: focusView, todoView: todoView,
                                            remindersView: remindersView, settingsView: settingsView)
        super.init()

        wireCallbacks()
        applyTheme()
        syncFocusUI()
        syncSettingsView()

        panel.contentView = container
        panel.title = tr("奶蛙小屋", "Naifrog")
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

    private(set) var roam = RoamSession()
    private var roamTimer: Timer?
    private var lastRoamTick = 0.0
    private var automaticBedWalk = false

    private var isRoomVisible: Bool {
        phase == .open && container.activePage == .room && !agendaSuspended
    }

    func askSeat() {
        guard roam.enabled, !hasActiveRoomAction, sleepStage == nil else { return }
        roam.ask()
        refreshRoam()
    }

    func chooseSeat() {
        guard roam.enabled, !hasActiveRoomAction, sleepStage == nil,
              roam.away || roam.question != nil else { return }
        startRoam(roam.away ? .returning : .leaving)
    }

    private func startRoam(_ action: RoamAction) {
        cancelDwell()
        roam.start(action, gap: container.roomView.currentGapUnits)
        updateSeatTimers()
        refreshRoam()
    }

    private func updateSeatTimers() {
        reminderManager.setAway(roam.away)
        idle.setAway(roam.away || sleepStage != nil)
        container.settingsView.idleSettings.away = roam.away
        floatingHeadPanel?.setFrogAway(roam.away || stage != nil)
    }

    private func cancelSeatQuestion() {
        if roam.question != nil {
            roam.cancelQuestion()
            refreshRoam()
        }
    }

    private func enterBedFromRoam(visible: Bool) {
        let automatic = automaticBedWalk
        automaticBedWalk = false
        if visible {
            startBedtimeSleep(automatic: automatic, atBed: true)
        } else {
            stopDrinking()
            stopExercise()
            stopReminderConfirmation()
            cancelDwell()
            sleepGapUnits = container.roomView.currentGapUnits
            sleepStartedAt = automatic ? nil : Date()
            enterSleepLoop(startTimer: false)
            if agendaStarted && !agendaSuspended {
                reconcileSleep(quietly: true)
            }
        }
    }

    private func completeRoamTransition(_ result: RoamAction, visible: Bool) {
        switch result {
        case .bed:
            enterBedFromRoam(visible: visible)
        case .returning:
            updateSeatTimers()
            if agendaStarted && !agendaSuspended {
                reconcileSleep(quietly: !visible)
            }
        default:
            updateSeatTimers()
        }
    }

    private func settleHiddenSleepTransition() {
        switch sleepStage {
        case .goToBed:
            enterSleepLoop(startTimer: false)
        case .sleepLoop:
            pauseSleepAnimation()
        case .wakeUpToChair:
            stopBedtimeSleep()
        case nil:
            break
        }
    }

    private func refreshRoam() {
        let room = container.roomView
        let visible = isRoomVisible
        if !visible {
            roamTimer?.invalidate()
            roamTimer = nil
            if roam.isTransitioning {
                if let result = roam.settle() {
                    completeRoamTransition(result, visible: false)
                    if result == .bed { return }
                }
            } else if roam.question != nil {
                roam.cancelQuestion()
            }
            room.displayRoam(roam.frame, interactive: roam.enabled, question: nil)
            return
        }
        let interrupted = agenda.current != nil || agendaDismissing || !room.agendaBubble.isHidden || celebrationTimer != nil
        if interrupted { roam.cancelQuestion() }
        var frame = roam.frame
        if interrupted, let x = roam.position {
            var attentive = WanderPose(.rest, 0)
            attentive.x = x
            frame = .standing(attentive)
        }
        room.displayRoam(frame, interactive: roam.enabled, question: roam.question)
        guard !interrupted, roam.away || roam.question != nil else {
            roamTimer?.invalidate()
            roamTimer = nil
            return
        }
        guard roamTimer == nil else { return }
        lastRoamTick = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                let now = ProcessInfo.processInfo.systemUptime
                let delta = now - self.lastRoamTick
                self.lastRoamTick = now
                let wasBusy = !self.roam.enabled
                let result = self.roam.advance(delta)
                if let result {
                    self.completeRoamTransition(result, visible: true)
                }
                self.refreshRoam()
                if wasBusy && self.roam.enabled && !self.pointerInside && !self.pinned { self.scheduleClose() }
            }
        }
        roamTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func wireCallbacks() {
        container.roomView.onCancelSeatQuestion = { [weak self] in self?.cancelSeatQuestion() }
        container.roomView.onFrog = { [weak self] in self?.askSeat() }
        container.roomView.onSeat = { [weak self] in self?.chooseSeat() }
        music.onChange = { [weak self] track, hint in
            self?.container.updateMusic(track, hint: hint)
            self?.floatingHeadPanel?.setMusicState(track?.playing)
        }
        container.musicView.onVisibility = { [weak self] in self?.music.visible = $0 }
        container.musicView.onAction = { [weak self] in self?.music.send($0) }
        container.musicView.onOpen = { [weak self] in self?.music.open($0) }
        container.musicView.onDragging = { [weak self] dragging in
            guard let self else { return }
            self.draggingMusic = dragging
            self.cancelDwell()
            self.updateMousePassthrough(at: NSEvent.mouseLocation)
            if !dragging && !self.pinned && !self.pointerInside { self.scheduleClose() }
        }
        container.onHeaderClick = { [weak self] in self?.toggleRoom() }
        container.onCloseSwipe = { [weak self] in self?.closeRoom() }
        container.onSelectPage = { [weak self] page in self?.selectPage(page) }
        container.roomView.onDesk = { [weak self] in self?.selectPage(.focus) }
        container.roomView.onDrink = { [weak self] in self?.startDrinking() }
        container.roomView.onExercise = { [weak self] in self?.startExerciseAction() }
        container.roomView.onBedClick = { [weak self] in self?.handleBedClick() }
        container.roomView.onConfirmReminder = { [weak self] in self?.confirmPendingReminder() }

        let requestTextFocus: () -> Void = { [weak self] in self?.enableTextInputFocus() }
        let editingChanged: (Bool) -> Void = { [weak self] editing in self?.setEditingText(editing) }

        let companion = container.settingsView.idleSettings
        companion.requestFocus = requestTextFocus
        companion.editingChanged = editingChanged
        companion.onPreview = { [weak self] in self?.idle.preview() ?? false }
        companion.changed = { [weak self] prefs in
            guard let self else { return }
            let old = self.idle.preferences
            self.idle.configure(prefs)
            if old.automaticSleep != prefs.automaticSleep || old.sleepStart != prefs.sleepStart || old.sleepEnd != prefs.sleepEnd {
                self.defaults.removeObject(forKey: self.skipKey)
            }
            self.reconcileSleep(quietly: true)
        }
        idle.busy = { [weak self] in
            guard let self else { return true }
            return self.hasActiveRoomAction || self.sleepStage != nil || self.isEditingText || self.draggingMusic ||
                self.activePopoverFrame != nil || !self.agenda.due(at: Date()).isEmpty
        }
        idle.present = { [weak self] in self?.showIdleStage() }
        idle.hide = { [weak self] in self?.hideIdleStage() }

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
        agendaPicker.onFrameChanged = container.todoView.onPopoverFrameChanged
        container.roomView.agendaBubble.onAction = { [weak self] action in self?.handleAgendaAction(action) }
        container.todoView.onFocusTodo = { [weak self] item in
            guard let self else { return }
            if !self.focusTimer.state.isActive {
                self.focusTimer.dismissCompleted()
                self.focusTimer.bindTodo(id: item.id, title: item.title)
            }
            self.selectPage(.focus)
        }

        container.remindersView.onPreviewReminder = { [weak self] kind in
            self?.triggerReminderAction(kind)
        }

        let weatherSettings = container.settingsView.weatherSettings
        weatherSettings.service = weather
        weatherSettings.rainAmbience = rainAmbience
        weatherSettings.input.onRequestFocus = requestTextFocus
        weatherSettings.input.onEditingChanged = editingChanged
        rainAmbience.onChange = { [weak self] in
            self?.container.settingsView.weatherSettings.syncRainControls()
        }
        container.roomView.onWeatherSettings = { [weak self] in
            guard let self else { return }
            self.selectPage(.settings)
            self.container.settingsView.selectTab(.weather)
        }
        container.roomView.onDismissWeatherHint = { [weak self] in self?.weather.dismissHint() }
        container.roomView.onWeatherVisibility = { [weak self] visible in self?.weather.setVisible(visible) }
        weather.onChange = { [weak self] display in
            guard let self else { return }
            self.container.roomView.updateWeather(display)
            self.rainAmbience.update(scene: display.scene)
            self.container.settingsView.weatherSettings.update(theme: self.appTheme, display: display)
        }

        container.settingsView.onLanguageSelected = { [weak self] in self?.onLanguageSelected?($0) }
        container.settingsView.onThemeSelected = { [weak self] theme in
            self?.appTheme = theme
        }
        container.settingsView.onToggleOvertimeFlow = { [weak self] enabled in
            self?.focusTimer.allowOvertimeFlow = enabled
        }
        container.settingsView.onTogglePin = { [weak self] isPinned in
            self?.pinned = isPinned
        }
        container.settingsView.onToggleHover = { [weak self] enabled in
            self?.opensOnHover = enabled
        }
        container.settingsView.onSelectRoomSize = { [weak self] size in
            self?.roomSize = size
        }
        container.settingsView.onSelectCollapsedStyle = { [weak self] style in
            self?.nonNotchCollapsedStyle = style
        }
        container.settingsView.onChangeDismissShortcut = { [weak self] shortcut in
            self?.dismissShortcut = shortcut
        }
        container.settingsView.onRecordingShortcutChanged = { [weak self] recording in
            self?.setRecordingShortcut(recording)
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

        container.settingsView.agendaSettings.onRequestAccess = container.settingsView.onSelectCalendarAction
        container.settingsView.agendaSettings.onChange = { [weak self] preferences in
            self?.agenda.preferences = preferences
            self?.rebuildAgenda()
        }

        focusTimer.onChange = { [weak self] in
            self?.syncFocusUI()
            self?.syncSettingsView()
        }
        focusTimer.onLifecycleEvent = { [weak self] event in
            self?.handleFocusLifecycle(event)
        }

        todoStore.onChange = { [weak self] in
            guard let self else { return }
            if let linked = self.focusTimer.linkedTodoID,
               !self.todoStore.items.contains(where: { $0.id == linked && !$0.isCompleted }) {
                self.focusTimer.bindTodo(id: nil, title: nil)
            }
            self.container.todoView.reload()
            self.container.focusView.reload()
            self.rebuildAgenda()
        }

        calendarBridge.onChange = { [weak self] in
            self?.container.todoView.reload()
            self?.syncSettingsView()
            self?.rebuildAgenda()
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
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            self?.lastTextActivity = ProcessInfo.processInfo.systemUptime
            return event
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: watched, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handlePointerEvent(event) }
        }) { monitors.append(monitor) }
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification,
                                               object: nil)
        music.start()
        startAgenda()
        reconcileSleep(quietly: true)
        idle.start()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(motionChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        weather.refresh()
        panel.orderFrontRegardless()
        syncNonNotchWindowState()
        pointerMoved(to: NSEvent.mouseLocation)
        showNonNotchFirstRunGuideIfNeeded()
    }

    @objc private func motionChanged() {
        container.refreshMusicMotion()
        floatingHeadPanel?.refreshMusicMotion()
        container.roomView.refreshWindowAnimation(suspended: agendaSuspended)
    }

    func stop() {
        dismissHotKey.deactivate()
        floatingHeadPanel?.orderOut(nil)
        floatingHeadPanel = nil
        nonNotchGuidePanel?.orderOut(nil)
        nonNotchGuidePanel = nil
        roamTimer?.invalidate()
        roamTimer = nil
        roam = RoamSession()
        automaticBedWalk = false
        container.roomView.refreshWindowAnimation(suspended: true)
        music.stop()
        idle.stop()
        weather.stop()
        rainAmbience.stopImmediate()
        agendaStarted = false
        sleepWakeTimer?.invalidate()
        celebrationRetry?.invalidate()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        agendaTimer?.invalidate()
        glanceTimer?.invalidate()
        agendaPicker.dismiss()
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

    private func showIdleStage() {
        guard stage == nil else { return }
        cancelSeatQuestion()
        cancelDwell()
        let start = container.look
        openPage(.room)
        // The stage clock owns both windows until the frog sits down again.
        animation?.invalidate()
        let metrics = container.metrics
        let geometry = BreakoutStage(metrics:metrics, room:container.roomView.roomLayout)
        let overlay = StageOverlayPanel(screen:screen,geometry:geometry)
        stage = overlay
        var base = start
        var lastOpening: Double?
        syncNonNotchWindowState()
        dismissHotKey.deactivate()
        overlay.onFrame = { [weak self] frame in
            guard let self else { return }
            self.container.roomView.updateBreakout(frame)
            guard frame.opening != lastOpening else { return }
            lastOpening = frame.opening
            self.container.look = base.toward(metrics.look(for:.open), fraction:frame.opening)
            if frame.opening == 1 { base = metrics.look(for:.closed) }
            self.syncPanelVisibilityForLook()
            self.updateMousePassthrough(at:NSEvent.mouseLocation)
        }
        overlay.onFinished = { [weak self] in
            guard let self else { return }
            let restoreSettings = self.idle.previewing
            self.idle.dismiss()
            if restoreSettings {
                self.cancelDwell()
                self.openPage(.settings)
                self.container.settingsView.selectTab(.companion)
            }
        }
        container.roomView.onStage = true
        container.frogAway = true
        floatingHeadPanel?.setFrogAway(true)
        let bindings = dismissShortcut.bindings.map { ($0.keyCode, $0.modifiers) }
        overlay.begin(preview:idle.previewing, muted:idle.preferences.muteKnocks, dismissBindings: bindings)
    }

    private func hideIdleStage() {
        stage?.finish()
        stage = nil
        container.roomView.updateBreakout(nil)
        container.roomView.onStage = false
        container.frogAway = false
        floatingHeadPanel?.setFrogAway(roam.away)
        container.look = container.metrics.look(for:.open)
        syncPanelVisibilityForLook()
        syncNonNotchWindowState()
        updateMousePassthrough(at:NSEvent.mouseLocation)
        pointerInside = hitArea.contains(NSEvent.mouseLocation)
        if !pointerInside && !pinned { scheduleClose() }
    }

    func toggleRoom() {
        if let stage { stage.requestReturn(); return }
        // The header may dismiss a task without completing it. Calendar alerts require acknowledgement.
        if let alert = agenda.current, let id = alert.todoID {
            agendaPicker.dismiss()
            agenda.resolve(alert, skipFollowing: false)
            clearAgendaBubble()
            agendaIndex = 0
            todoStore.dismissReminder(id: id)
            closeRoom()
            return
        }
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
        if page != .room && stage != nil { idle.dismiss() }
        guard page == .room || !isReminderLockedOpen else { return }
        if page != container.activePage {
            endTextEditing()
            container.todoView.dismissPickers()
            container.settingsView.resetToDefaultTab()
            container.activePage = page
            if page != .room {
                autoExpanded = false
                syncDismissHotKey()
                if celebrationTimer != nil { stopCelebration() }
                settleHiddenSleepTransition()
            }
            refreshRoam()
            if page == .room {
                if sleepStage == .sleepLoop && isRoomVisible {
                    resumeSleepAnimation()
                }
            } else if page == .todo {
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

    func closeRoom(force: Bool = false, fast: Bool = false) {
        if stage != nil { idle.dismiss() }
        if !force && isReminderLockedOpen {
            selectPage(.room)
            return
        }
        autoExpanded = false
        dismissHotKey.deactivate()
        endTextEditing()
        setRecordingShortcut(false)
        container.todoView.dismissPickers()
        pendingReminderKind = nil
        stopDrinking()
        stopExercise()
        stopCelebration()
        stopReminderConfirmation()
        transition(to: .closed, duration: fast ? NotchMetrics.fastCloseDuration : NotchMetrics.motionDuration)
    }

    private func markAutoExpanded() {
        autoExpanded = true
        syncDismissHotKey()
    }

    private func syncDismissHotKey() {
        let shouldArm = autoExpanded && phase == .open && stage == nil
            && !isEditingText && !isRecordingShortcut && dismissShortcut.isEnabled
        if shouldArm {
            dismissHotKey.activate(shortcut: dismissShortcut) { [weak self] in
                self?.dismissAutoExpanded()
            }
        } else {
            dismissHotKey.deactivate()
        }
    }

    /// Instantly stops any auto-expanded animation/reminder and collapses the notch (~100ms).
    func dismissAutoExpanded() {
        if let stage {
            stage.requestReturn()
            return
        }
        if let kind = pendingReminderKind ?? activeConfirmationKind {
            reminderManager.resetCountdown(for: kind)
        }
        if let alert = agenda.current {
            agendaPicker.dismiss()
            agenda.resolve(alert, skipFollowing: false)
            if let id = alert.todoID {
                todoStore.dismissReminder(id: id)
            }
            clearAgendaBubble()
            agendaIndex = 0
            armAgenda()
        }
        queuedCelebration = nil
        celebrationRetry?.invalidate()
        celebrationRetry = nil
        closeRoom(force: true, fast: true)
    }

    private func setRecordingShortcut(_ recording: Bool) {
        guard isRecordingShortcut != recording else { return }
        isRecordingShortcut = recording
        if recording {
            enableTextInputFocus()
            cancelDwell()
        } else if !isEditingText {
            panel.allowsKeyInput = false
            if phase == .open && !pointerInside && !pinned && !hasActiveRoomAction {
                scheduleClose()
            }
        }
        syncDismissHotKey()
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
            lastTextActivity = ProcessInfo.processInfo.systemUptime
            cancelDwell()
        } else if !isRecordingShortcut {
            panel.allowsKeyInput = false
            if phase == .open && !pointerInside && !pinned && !hasActiveRoomAction {
                scheduleClose()
            }
        }
        syncDismissHotKey()
    }

    private var editingDraft: Bool {
        // Return leaves the new-task field focused for continuous entry. Don't block indefinitely
        // on an idle empty field, and never interrupt composition or an unfinished draft.
        let editor = panel.firstResponder as? NSTextView
        let emptyAndIdle = editor?.string.isEmpty == true && editor?.hasMarkedText() == false &&
            ProcessInfo.processInfo.systemUptime - lastTextActivity > 2
        return isEditingText && !emptyAndIdle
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
        container.settingsView.idleSettings.update(idle.preferences, theme:appTheme)
        container.musicView.theme = appTheme
        container.settingsView.weatherSettings.update(theme: appTheme, display: weather.display(at: Date()))
        container.focusView.applyTheme(appTheme)
        container.todoView.applyTheme(appTheme)
        container.remindersView.applyTheme(appTheme)
        syncSettingsView()
    }

    private func syncSettingsView() {
        container.settingsView.agendaSettings.configure(
            theme: appTheme,
            preferences: agenda.preferences,
            calendars: calendarBridge.writableCalendars,
            selectedCalendar: calendarBridge.selectedWritableCalendar,
            calendarCount: calendarBridge.writableCalendars.count,
            auth: calendarBridge.authState
        )
        container.settingsView.update(
            theme: appTheme,
            allowOvertimeFlow: focusTimer.allowOvertimeFlow,
            pinned: pinned,
            opensOnHover: opensOnHover,
            roomSize: roomSize,
            hasPhysicalNotch: container.metrics.hasPhysicalNotch,
            collapsedStyle: nonNotchCollapsedStyle,
            dismissShortcut: dismissShortcut
        )
    }

    private func handleFocusLifecycle(_ event: FocusLifecycleEvent) {
        guard case .completed(let duration, _, _) = event else { return }
        if stage != nil { idle.dismiss() }
        let mins = max(1, Int(round(duration / 60)))
        let suffix = focusTimer.linkedTodoID == nil ? "✦" : tr("· 点这里查看关联待办", "· View linked task")
        queuedCelebration = tr("专注 \(mins) 分钟完成 \(suffix)", "Focus complete · \(mins) min \(suffix)")
        playWhenAvailable()
    }

    func previewCelebration() {
        guard queuedCelebration == nil, !hasActiveRoomAction, !isEditingText,
              activePopoverFrame == nil, !draggingMusic else { return }
        queuedCelebration = tr("庆祝试播 ✦", "Celebration preview ✦")
        playWhenAvailable()
    }

    private func playWhenAvailable() {
        celebrationRetry?.invalidate()
        celebrationRetry = nil
        guard let label = queuedCelebration, !agendaSuspended else { return }
        if !hasActiveRoomAction && !editingDraft && activePopoverFrame == nil &&
            !draggingMusic && agenda.due(at: Date()).isEmpty {
            cancelDwell()
            openPage(.room)
            markAutoExpanded()
            if sleepStage == .sleepLoop {
                wakeFromSleep()
            } else {
                queuedCelebration = nil
                startFocusCelebration(label: label)
                return
            }
        }
        celebrationRetry = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.playWhenAvailable() }
        }
    }

    private func startFocusCelebration(label: String) {
        cancelDwell()
        let start = ProcessInfo.processInfo.systemUptime
        let reduced = roam.away || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        container.roomView.focusCelebration = FocusCelebrationState(time: 0, label: label, reduced: reduced)
        let timer = Timer(timeInterval: reduced ? 0.1 : 1.0 / 60, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                if elapsed < FocusCelebrationState.duration {
                    self.container.roomView.focusCelebration = FocusCelebrationState(time: elapsed, label: label, reduced: reduced)
                } else {
                    self.stopCelebration()
                    if !self.pointerInside && !self.pinned && !self.isEditingText && !self.hasActiveRoomAction {
                        self.scheduleClose()
                    }
                }
            }
        }
        celebrationTimer = timer
        refreshRoam()
        RunLoop.main.add(timer, forMode: .common)
    }

    private func stopCelebration() {
        guard celebrationTimer != nil else { return }
        celebrationTimer?.invalidate()
        celebrationTimer = nil
        container.roomView.focusCelebration = nil
        refreshRoam()
        if agendaStarted { reconcileSleep(quietly: true) }
    }

    // MARK: - Scheduled Reminders (Water & Exercise)

    private func handleScheduledReminder(_ kind: ReminderKind) {
        guard !roam.away else { return }
        if sleepStage != nil {
            reminderManager.resetCountdown(for: kind)
            return
        }
        // Don't abruptly steal focus while user is typing, using a date picker, or in another active room action.
        if editingDraft || draggingMusic || activePopoverFrame != nil || hasActiveRoomAction || queuedCelebration != nil || agendaSuspended {
            reminderManager.deferTrigger(for: kind, by: 10)
            return
        }
        triggerReminderAction(kind)
    }

    /// Unified room action dispatcher for reminders: expands notch, plays the corresponding frog action,
    /// and upon returning to the chair enters the side-glance + clickable confirmation bubble state.
    func triggerReminderAction(_ kind: ReminderKind) {
        guard !hasActiveRoomAction, !roam.away else { return }
        cancelSeatQuestion()
        NSSound(named: "Tink")?.play()
        stopDrinking()
        stopExercise()
        pendingReminderKind = kind
        stopBedtimeSleep()
        stopReminderConfirmation()
        selectPage(.room)
        if phase != .open {
            transition(to: .open)
        }
        markAutoExpanded()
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
        markAutoExpanded()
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
        agenda.current != nil || agendaDismissing || pendingReminderKind != nil || (activeConfirmationKind != nil && confirmationDismissStartUptime == nil)
    }

    private func startExerciseAction(forceWhenOpening: Bool = false) {
        cancelSeatQuestion()
        if roam.away { if roam.enabled { startRoam(.exercise) }; return }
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

    func handleBedClick() {
        guard !hasActiveRoomAction else { return }
        if sleepStage == .sleepLoop {
            if let wake = sleepSchedule.wakeDate(at: Date()) {
                defaults.set(wake, forKey: skipKey)
            }
            wakeFromSleep(disturbed: true)
            reconcileSleep()
        } else if sleepStage == nil {
            startBedtimeSleep()
        }
    }

    func startBedtimeSleep(automatic: Bool = false, atBed: Bool = false) {
        guard isRoomVisible, sleepStage == nil else { return }
        cancelSeatQuestion()
        if roam.away {
            guard roam.enabled else { return }
            automaticBedWalk = automatic
            startRoam(.bed)
            return
        }
        stopDrinking()
        stopExercise()
        stopReminderConfirmation()
        cancelDwell()

        let now = ProcessInfo.processInfo.systemUptime
        sleepGapUnits = container.roomView.currentGapUnits
        sleepStage = .goToBed
        reminderManager.setSleeping(true)
        updateSeatTimers()
        let offset = atBed ? BedtimeSleep(stage:.goToBed,time:0,gapUnits:sleepGapUnits).tA_WalkEnd : 0
        sleepStageStartUptime = now - offset
        sleepClockStartUptime = now
        sleepWakeStartClock = nil
        sleepDisturbedWake = false
        sleepStartedAt = automatic ? nil : Date()
        if !automatic { reconcileSleep() }
        container.roomView.bedtimeSleep = BedtimeSleep(stage: .goToBed, time: offset, gapUnits: sleepGapUnits)
        startSleepAnimationLoop()
    }

    private func enterSleepLoop(startTimer: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        sleepStage = .sleepLoop
        reminderManager.setSleeping(true)
        roam = RoamSession()
        updateSeatTimers()
        refreshRoam()
        sleepStageStartUptime = now
        sleepClockStartUptime = now
        sleepWakeStartClock = nil
        sleepDisturbedWake = false
        container.roomView.bedtimeSleep = BedtimeSleep(
            stage: .sleepLoop, time: 0, sleepClock: 0, gapUnits: sleepGapUnits
        )
        if startTimer {
            startSleepAnimationLoop()
        } else {
            pauseSleepAnimation()
        }
    }

    private func startSleepAnimationLoop() {
        sleepTimer?.invalidate()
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
                        self.enterSleepLoop(startTimer: self.container.activePage == .room && !self.agendaSuspended)
                        if !self.hasActiveRoomAction && !self.pointerInside && !self.pinned && !self.isEditingText {
                            self.scheduleClose()
                        }
                    }

                case .sleepLoop:
                    let sleepClock = tick - self.sleepClockStartUptime
                    self.container.roomView.bedtimeSleep = BedtimeSleep(
                        stage: .sleepLoop, time: stageElapsed, sleepClock: sleepClock, gapUnits: self.sleepGapUnits
                    )

                case .wakeUpToChair:
                    let sleepClock = tick - self.sleepClockStartUptime
                    let pose = BedtimeSleep(
                        stage: .wakeUpToChair,
                        time: stageElapsed,
                        sleepClock: sleepClock,
                        wakeStartSleepClock: self.sleepWakeStartClock,
                        disturbedWake: self.sleepDisturbedWake,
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

    private func pauseSleepAnimation() {
        sleepTimer?.invalidate()
        sleepTimer = nil
    }

    private func resumeSleepAnimation() {
        guard sleepStage == .sleepLoop, sleepTimer == nil else { return }
        startSleepAnimationLoop()
    }

    func wakeFromSleep(disturbed: Bool = false) {
        guard sleepStage == .sleepLoop else { return }
        cancelDwell()
        sleepStartedAt = nil

        let now = ProcessInfo.processInfo.systemUptime
        let sleepClock = max(0, now - sleepClockStartUptime)
        sleepWakeStartClock = sleepClock
        sleepDisturbedWake = disturbed
        sleepStage = .wakeUpToChair
        sleepStageStartUptime = now
        container.roomView.bedtimeSleep = BedtimeSleep(
            stage: .wakeUpToChair,
            time: 0,
            sleepClock: sleepClock,
            wakeStartSleepClock: sleepClock,
            disturbedWake: disturbed,
            gapUnits: sleepGapUnits
        )
        startSleepAnimationLoop()
    }

    private var sleepSchedule: SleepSchedule {
        let prefs = idle.preferences
        return SleepSchedule(enabled: prefs.automaticSleep, start: prefs.sleepStart, end: prefs.sleepEnd)
    }

    private let skipKey = "sleep.skippedWakeDate"

    // A single wall-clock alarm covers the next bedtime or wake-up. Reconcile on
    // launch, system wake and clock changes instead of replaying missed animations.
    func reconcileSleep(quietly: Bool = false) {
        sleepWakeTimer?.invalidate()
        sleepWakeTimer = nil
        guard agendaStarted, !agendaSuspended else { return }
        let now = Date()
        let schedule = sleepSchedule
        let skipped = defaults.object(forKey: skipKey) as? Date
        let wake = schedule.wakeDate(at: now, skipped: skipped)
        let manualWake = sleepStartedAt.flatMap { schedule.next(schedule.end, after: $0) }
        var next = schedule.enabled ? (wake ?? schedule.next(schedule.start, after: now)) : nil
        var wantsSleep = wake != nil
        if sleepStartedAt != nil {
            next = (idle.preferences.sleepProtection || schedule.enabled) ? manualWake : nil
            wantsSleep = next.map { $0 > now } ?? true
        }
        let inBed = sleepStage == .sleepLoop || sleepStage == .goToBed || roam.motion?.action == .bed
        if wantsSleep != inBed {
            if hasActiveRoomAction || !agenda.due(at: now).isEmpty || queuedCelebration != nil ||
                editingDraft || activePopoverFrame != nil || draggingMusic {
                next = now.addingTimeInterval(1)
            } else {
                let animate = !quietly && (phase != .open || container.activePage == .room)
                if animate {
                    openPage(.room)
                    markAutoExpanded()
                }
                if wantsSleep {
                    if animate {
                        startBedtimeSleep(automatic: true)
                    } else {
                        sleepGapUnits = container.roomView.currentGapUnits
                        enterSleepLoop(startTimer: isRoomVisible)
                    }
                } else {
                    if animate { wakeFromSleep() } else { stopBedtimeSleep(); return }
                    next = schedule.enabled ? schedule.next(schedule.start, after: now) : nil
                }
            }
        }
        reminderManager.setSleeping(sleepStage != nil || roam.motion?.action == .bed || wake != nil)
        guard let next else { return }
        let alarm = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.reconcileSleep() }
        }
        sleepWakeTimer = alarm
        RunLoop.main.add(alarm, forMode: .common)
    }

    private func stopBedtimeSleep() {
        guard sleepStage != nil else { return }
        sleepTimer?.invalidate()
        sleepTimer = nil
        sleepStage = nil
        updateSeatTimers()
        sleepWakeStartClock = nil
        sleepDisturbedWake = false
        sleepStartedAt = nil
        container.roomView.bedtimeSleep = nil
        if agendaStarted && !agendaSuspended {
            reconcileSleep(quietly: true)
        } else {
            let skipped = defaults.object(forKey: skipKey) as? Date
            reminderManager.setSleeping(sleepSchedule.wakeDate(at: Date(), skipped: skipped) != nil)
        }
    }

    private var hasActiveRoomAction: Bool {
        let sleepTransitioning = sleepStage == .goToBed || sleepStage == .wakeUpToChair
        return stage != nil || agenda.current != nil || agendaDismissing || drinkTimer != nil || exerciseTimer != nil
            || sleepTransitioning || celebrationTimer != nil
            || reminderConfirmationTimer != nil || pendingReminderKind != nil || roam.isTransitioning
    }

    private func startDrinking(forceWhenOpening: Bool = false) {
        cancelSeatQuestion()
        if roam.away { if roam.enabled { startRoam(.water) }; return }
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
            stage?.pointerMoved(to:point, time:event.timestamp)
            pointerMoved(to: point)
        }
    }

    func outsideClick(at point: CGPoint) {
        if let pop = activePopoverFrame {
            if pop.insetBy(dx: -4, dy: -4).contains(point) { return }
            container.todoView.dismissPickers()
            agendaPicker.dismiss()
            if hitArea.contains(point) { return }
        }
        if let stage {
            if container.roomView.hitsBreakout(at:point) { stage.requestReturn() }
            return
        }
        if isReminderLockedOpen { return }
        if phase == .open && !hitArea.contains(point) { closeRoom() }
    }

    func pointerMoved(to point: CGPoint) {
        updateMousePassthrough(at: point)
        let inPopover = activePopoverFrame?.insetBy(dx: -6, dy: -6).contains(point) ?? false
        let metrics = container.metrics
        let inside: Bool
        if phase != .open && !metrics.hasPhysicalNotch {
            if nonNotchCollapsedStyle == .floatingHead {
                inside = floatingHeadPanel?.frame.insetBy(dx: -3, dy: -3).contains(point) == true
            } else {
                inside = metrics.topEdgeTriggerRect.contains(point)
            }
        } else {
            inside = hitArea.contains(point) || inPopover
        }
        guard inside != pointerInside else { return }
        pointerInside = inside
        cancelDwell()
        if inside {
            if phase != .open {
                if metrics.hasPhysicalNotch {
                    transition(to: .hovering)
                    if opensOnHover { scheduleOpen() }
                } else if opensOnHover && floatingHeadPanel?.isDragging != true && !IdleMonitor.isFullScreen() {
                    scheduleOpen(delay: NotchMetrics.edgeHoverDelay)
                }
            }
        } else if phase == .open {
            if !pinned && !isEditingText && !isRecordingShortcut && activePopoverFrame == nil { scheduleClose() }
        } else if metrics.hasPhysicalNotch {
            transition(to: .closed)
        }
    }

    private var hitArea: CGRect { container.metrics.screenRect(for: phase).insetBy(dx: -4, dy: -4) }

    private func updateMousePassthrough(at point: CGPoint) {
        let ignores = !draggingMusic && !container.containsScreenPoint(point)
        if panel.ignoresMouseEvents != ignores { panel.ignoresMouseEvents = ignores }
    }

    private func scheduleOpen(delay: TimeInterval = NotchMetrics.hoverDelay) {
        setDwell(delay: delay) { [weak self] in
            guard let self, self.pointerInside, self.opensOnHover, self.phase != .open else { return }
            if !self.container.metrics.hasPhysicalNotch && IdleMonitor.isFullScreen() { return }
            self.transition(to: .open)
        }
    }

    private func scheduleClose() {
        guard roam.enabled, !hasActiveRoomAction, !draggingMusic, !isEditingText, !isRecordingShortcut, activePopoverFrame == nil else { return }
        setDwell(delay: NotchMetrics.closeDelay) { [weak self] in
            guard let self, !self.pointerInside, !self.pinned, !self.isEditingText, !self.isRecordingShortcut,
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

    private func transition(to next: NotchPhase, duration: TimeInterval = NotchMetrics.motionDuration) {
        cancelDwell()
        guard phase != next else { return }
        phase = next
        if next == .closed {
            autoExpanded = false
        }
        syncDismissHotKey()
        if next != .open {
            settleHiddenSleepTransition()
        }
        refreshRoam()
        if isRoomVisible {
            if sleepStage == .sleepLoop {
                resumeSleepAnimation()
            }
        }
        if next == .open {
            syncNonNotchWindowState()
        }
        animation?.invalidate()
        let target = container.metrics.look(for: next)
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            container.look = target
            syncPanelVisibilityForLook()
            syncNonNotchWindowState()
            updateMousePassthrough(at: NSEvent.mouseLocation)
            return
        }
        let startLook = container.look
        let startTime = ProcessInfo.processInfo.systemUptime
        let animDuration = max(0.05, duration)
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                let progress = min(1, (ProcessInfo.processInfo.systemUptime - startTime) / animDuration)
                let eased = 1 - pow(1 - progress, 3)
                self.container.look = startLook.toward(target, fraction: eased)
                self.syncPanelVisibilityForLook()
                self.updateMousePassthrough(at: NSEvent.mouseLocation)
                if progress == 1 {
                    timer.invalidate()
                    self.syncNonNotchWindowState()
                }
            }
        }
        animation = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func syncPanelVisibilityForLook() {
        if container.metrics.hidesCollapsedBar && container.look.roomAlpha <= 0.01 && stage == nil {
            if panel.alphaValue != 0 { panel.alphaValue = 0 }
        } else if panel.alphaValue != 1 {
            panel.alphaValue = 1
        }
    }

    private func syncNonNotchWindowState() {
        let metrics = container.metrics
        let showFloatingHead = !metrics.hasPhysicalNotch
            && nonNotchCollapsedStyle == .floatingHead
            && phase != .open
            && stage == nil
        if showFloatingHead {
            let headPanel = floatingHeadPanel ?? makeFloatingHeadPanel(metrics: metrics)
            headPanel.update(metrics: metrics, visible: true)
            headPanel.setFrogAway(roam.away)
        } else {
            floatingHeadPanel?.update(metrics: metrics, visible: false)
        }
        syncPanelVisibilityForLook()
    }

    private func makeFloatingHeadPanel(metrics: NotchMetrics) -> FloatingHeadPanel {
        let head = FloatingHeadPanel(metrics: metrics, headImage: headImage)
        head.onClick = { [weak self] in self?.toggleRoom() }
        head.onHoverChanged = { [weak self] inside in
            guard let self else { return }
            if inside {
                self.pointerInside = true
                if self.opensOnHover && !head.isDragging && self.phase != .open && !IdleMonitor.isFullScreen() {
                    self.scheduleOpen(delay: NotchMetrics.edgeHoverDelay)
                }
            } else {
                self.pointerInside = false
                self.cancelDwell()
            }
        }
        head.onDragMoved = { [weak self] fraction in
            guard let self else { return }
            self.cancelDwell()
            self.nonNotchHeadFraction = fraction
            self.container.metrics = NotchMetrics(screen: self.screen, roomSize: self.roomSize,
                                                  collapsedStyle: self.nonNotchCollapsedStyle,
                                                  headFraction: fraction)
        }
        head.onDragEnded = { [weak self] fraction in
            guard let self else { return }
            self.nonNotchHeadFraction = fraction
            NonNotchCollapsedStyle.saveHeadFraction(fraction)
            self.container.metrics = NotchMetrics(screen: self.screen, roomSize: self.roomSize,
                                                  collapsedStyle: self.nonNotchCollapsedStyle,
                                                  headFraction: fraction)
        }
        floatingHeadPanel = head
        return head
    }

    private func showNonNotchFirstRunGuideIfNeeded() {
        let key = "nonNotchGuided.v1"
        guard !container.metrics.hasPhysicalNotch,
              Bundle.main.bundleIdentifier != nil,
              !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        let text = tr("鼠标移到屏幕最上方正中即可呼出奶蛙", "Move cursor to top center to open Naifrog")
        let width: CGFloat = AppLanguage.current == .english ? 268 : 244
        let height: CGFloat = 30
        let f = container.metrics.screenFrame
        let rect = CGRect(x: f.midX - width / 2, y: f.maxY - height - 8, width: width, height: height)
        let tip = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        tip.isOpaque = false
        tip.backgroundColor = .clear
        tip.hasShadow = true
        tip.ignoresMouseEvents = true
        tip.hidesOnDeactivate = false
        tip.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        tip.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        let pill = NSView(frame: CGRect(origin: .zero, size: rect.size))
        pill.wantsLayer = true
        pill.layer?.backgroundColor = NSColor.hex(0x1C1A17, alpha: 0.94).cgColor
        pill.layer?.cornerRadius = 15
        pill.layer?.borderWidth = 1
        pill.layer?.borderColor = NSColor.hex(0xF4C858, alpha: 0.55).cgColor
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 11.5, weight: .semibold)
        label.textColor = .hex(0xF7F1E3)
        label.alignment = .center
        label.frame = CGRect(x: 10, y: 6, width: width - 20, height: 18)
        pill.addSubview(label)
        tip.contentView = pill
        nonNotchGuidePanel = tip
        tip.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) { [weak self, weak tip] in
            tip?.orderOut(nil)
            if self?.nonNotchGuidePanel === tip { self?.nonNotchGuidePanel = nil }
        }
    }

    @objc private func screensChanged() {
        guard let updated = Self.preferredScreen() else { return }
        screen = updated
        updatePlacement()
        syncSettingsView()
    }

    private func updatePlacement() {
        if stage != nil { idle.dismiss() }
        animation?.invalidate()
        container.metrics = NotchMetrics(screen: screen, roomSize: roomSize,
                                         collapsedStyle: nonNotchCollapsedStyle,
                                         headFraction: nonNotchHeadFraction)
        container.look = container.metrics.look(for: phase)
        panel.setFrame(container.metrics.panelFrame, display: true)
        syncNonNotchWindowState()
        pointerMoved(to: NSEvent.mouseLocation)
    }
    func setSuspended(_ suspended: Bool) {
        agendaSuspended = suspended
        rainAmbience.setSuspended(suspended)
        if suspended {
            settleHiddenSleepTransition()
            refreshRoam()
            sleepWakeTimer?.invalidate()
            celebrationRetry?.invalidate()
            container.roomView.refreshWindowAnimation(suspended: true)
            agendaTimer?.invalidate()
        } else {
            refreshRoam()
            if isRoomVisible && sleepStage == .sleepLoop { resumeSleepAnimation() }
            container.roomView.refreshWindowAnimation()
            reconcileSleep(quietly: true)
            playWhenAvailable()
        }
    }

    func startAgenda() {
        agendaStarted = true
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self, selector: #selector(agendaWake), name: name, object: nil)
        }
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            workspace.addObserver(self, selector: #selector(agendaSleep), name: name, object: nil)
        }
        for name in [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange, .NSCalendarDayChanged] {
            NotificationCenter.default.addObserver(self, selector: #selector(clockChanged), name: name, object: nil)
        }
        agenda.activate(at: Date())
        rebuildAgenda()
    }
}

// MARK: - Timed tasks and calendar occurrences
private extension NotchController {
    @objc func agendaSleep() {
        music.stop()
        setSuspended(true)
    }

    @objc func agendaWake() {
        music.start()
        weather.refresh()
        agenda.activate(at: Date())
        focusTimer.loadTodayStats()
        syncFocusUI()
        calendarBridge.refreshAuthorizationAndEvents()
        setSuspended(false)
    }

    @objc func clockChanged() {
        weather.refresh()
        focusTimer.loadTodayStats()
        syncFocusUI()
        calendarBridge.refreshAuthorizationAndEvents()
        reconcileSleep(quietly: true)
        playWhenAvailable()
    }

    func rebuildAgenda() {
        guard agendaStarted else { return }
        let wasShowing = agenda.current != nil
        agenda.rebuild(todos: todoStore.items, events: calendarBridge.reminderEvents, now: Date())
        if wasShowing && agenda.current == nil {
            agendaPicker.dismiss()
            clearAgendaBubble()
            finishAgendaBatchIfIdle()
        }
        armAgenda()
    }

    func armAgenda(retry: Bool = false) {
        agendaTimer?.invalidate()
        agendaTimer = nil
        guard agendaStarted, !agendaSuspended, !agendaDismissing else { return }
        let now = Date()
        let next: Date?
        if let active = agenda.current {
            showAgenda(active, now: now)
            next = agenda.planned.first { $0.fireDate > now }?.fireDate
        } else if retry {
            next = now.addingTimeInterval(1)
        } else {
            next = agenda.planned.first?.fireDate
        }
        guard let next else { return }
        let timer = Timer(fire: max(now.addingTimeInterval(0.05), next), interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.deliverAgenda() }
        }
        agendaTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func deliverAgenda() {
        guard agendaStarted, !agendaSuspended, !agendaDismissing else { return }
        let now = Date()
        guard agenda.current == nil, let next = agenda.due(at: now).first else {
            armAgenda()
            return
        }
        if let start = next.eventStart, !next.isAllDay, start <= now {
            rebuildAgenda()
            return
        }
        if editingDraft || draggingMusic || activePopoverFrame != nil {
            if container.activePage == .todo { container.todoView.refreshDueLabels() }
            armAgenda(retry: true)
            return
        }
        if stage != nil { idle.dismiss() }
        if sleepStage == .sleepLoop {
            selectPage(.room)
            if phase != .open { transition(to: .open) }
            wakeFromSleep(disturbed: false)
        }
        guard !hasActiveRoomAction else {
            armAgenda(retry: true)
            return
        }
        cancelDwell()
        selectPage(.room)
        if phase != .open { transition(to: .open) }
        markAutoExpanded()
        agenda.didPresent(next)
        agendaIndex += 1
        showAgenda(next, now: now)
        animateAgenda(dismissing: false)
        armAgenda()
    }

    func showAgenda(_ alert: AgendaAlert, now: Date) {
        let total = agendaIndex + agenda.due(at: now).filter { $0.id != alert.id }.count
        refreshRoam()
        container.roomView.showAgenda(alert, position: total > 1 ? "\(agendaIndex)/\(total)" : "")
    }

    func handleAgendaAction(_ action: AgendaAction) {
        guard let alert = agenda.current, !agendaDismissing else { return }
        switch action {
        case .confirm:
            finishAgenda(alert) {
                if let id = alert.todoID {
                    todoStore.markCompleted(id: id)
                    container.todoView.animateCompletion(for: id)
                }
            }
        case .skip:
            finishAgenda(alert, skip: true) {}
        case .postpone(let minutes):
            guard let id = alert.todoID else { return }
            finishAgenda(alert) {
                todoStore.setDueDate(id: id, date: Date().addingTimeInterval(TimeInterval(minutes * 60)))
            }
        case .cancel:
            guard let id = alert.todoID else { return }
            finishAgenda(alert) { todoStore.setDueDate(id: id, date: nil) }
        case .customize:
            guard let id = alert.todoID else { return }
            let picker = AgendaTimePicker(date: nil, theme: .cozyRoom)
            picker.onChoose = { [weak self] date in
                guard let self, self.agenda.current?.id == alert.id else { return }
                self.finishAgenda(alert) { self.todoStore.setDueDate(id: id, date: date) }
            }
            agendaPicker.show(content: picker, size: AgendaTimePicker.size, anchoredTo: container.roomView.agendaBubble)
        }
    }

    func finishAgenda(_ alert: AgendaAlert, skip: Bool = false, update: () -> Void) {
        agendaDismissing = true
        agendaPicker.dismiss()
        agenda.resolve(alert, skipFollowing: skip)
        update()
        animateAgenda(dismissing: true)
    }

    func animateAgenda(dismissing: Bool) {
        glanceTimer?.invalidate()
        let start = ProcessInfo.processInfo.systemUptime
        let room = container.roomView
        let initial = dismissing ? room.agendaGlance : 0
        room.agendaBubble.alphaValue = initial
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                let fraction = min(1, (ProcessInfo.processInfo.systemUptime - start) / 0.24)
                let t = CGFloat(fraction * fraction * (3 - 2 * fraction))
                let amount = dismissing ? initial * (1 - t) : t
                room.agendaGlance = amount
                room.agendaBubble.alphaValue = amount
                if fraction >= 1 {
                    timer.invalidate()
                    if dismissing {
                        self.clearAgendaBubble()
                        self.finishAgendaBatchIfIdle()
                        self.armAgenda()
                    }
                }
            }
        }
        glanceTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func clearAgendaBubble() {
        glanceTimer?.invalidate()
        glanceTimer = nil
        agendaDismissing = false
        container.roomView.hideAgenda()
        refreshRoam()
    }

    func finishAgendaBatchIfIdle() {
        guard agenda.due(at: Date()).isEmpty else { return }
        agendaIndex = 0
        if queuedCelebration != nil {
            playWhenAvailable()
        } else {
            pointerInside = hitArea.contains(NSEvent.mouseLocation)
            if !pointerInside && !pinned { scheduleClose() }
        }
    }
}
