import AppKit

@main struct CompanionTests {
    @MainActor static func main() throws {
        let suite = "companion-test-\(UUID())"
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier:"Asia/Shanghai")!
        func date(_ day:Int, _ hour:Int, _ minute:Int = 0) -> Date {
            calendar.date(from:DateComponents(year:2026,month:12,day:day,hour:hour,minute:minute))!
        }
        let night = SleepSchedule(enabled:true, start:1320, end:480, calendar:calendar)
        let wake = date(22,8)
        precondition(night.wakeDate(at:date(21,21,59)) == nil)
        precondition(night.wakeDate(at:date(21,22)) == wake)
        precondition(night.wakeDate(at:date(22,0)) == wake)
        precondition(night.wakeDate(at:date(22,7,59), skipped:wake) == nil)
        precondition(night.wakeDate(at:wake) == nil)
        precondition(night.wakeDate(at:date(22,22), skipped:wake) == date(23,8))
        let nap = SleepSchedule(enabled:true, start:720, end:780, calendar:calendar)
        precondition(nap.wakeDate(at:date(22,12)) == date(22,13))
        precondition(nap.next(720, after:date(22,13)) == date(23,12))
        precondition(SleepSchedule(enabled:false,start:720,end:780,calendar:calendar).wakeDate(at:date(22,12)) == nil)
        var prefs = IdlePreferences()
        precondition(!prefs.automaticSleep && prefs.sleepProtection)
        prefs.automaticSleep = true
        prefs.sleepProtection = false
        prefs.save(to:defaults)
        precondition(IdlePreferences.load(from:defaults) == prefs)
        let reminders = ReminderManager(defaults:defaults)
        reminders.setEnabled(true, for:.water)
        reminders.deferTrigger(for:.water, by:4)
        reminders.setSleeping(true)
        reminders.setEnabled(true, for:.exercise)
        precondition(reminders.remainingSeconds(for:.water) == nil && reminders.remainingSeconds(for:.exercise) == nil)
        reminders.setSleeping(false)
        precondition(reminders.remainingSeconds(for:.water)! > 2699 && reminders.remainingSeconds(for:.exercise)! > 3599)
        reminders.stop()

        var clock = 0.0
        var completed = 0
        var sounds = [String]()
        let focus = FocusTimer(defaults:defaults, uptime:{clock}, playSound:{sounds.append($0)})
        focus.onLifecycleEvent = { event in
            if case .completed = event { completed += 1 }
        }
        focus.setMinutes(2)
        focus.start()
        clock = 62
        focus.tick()
        precondition(focus.notchRingText == "58s")
        clock = 120
        focus.tick()
        precondition(completed == 1 && focus.todayFocusMinutes == 2)
        focus.allowOvertimeFlow = true
        focus.startShortBreak()
        clock += 301
        focus.tick()
        precondition(!focus.isShortBreak && focus.targetMinutes == 2 && focus.state == .idle)
        precondition(completed == 1 && focus.todayCompletedSessions == 1 && focus.todayFocusMinutes == 2)
        focus.startShortBreak()
        focus.cancel()
        precondition(focus.targetMinutes == 2)
        focus.start()
        clock += 151
        focus.tick()
        precondition(focus.state == .overtimeRunning && completed == 1)
        focus.togglePause()
        clock += 200
        focus.finishOvertimeSession()
        precondition(focus.todayFocusMinutes == 5 && completed == 2)
        focus.start()
        focus.cancel()
        precondition(completed == 2 && sounds == ["Glass","Tink","Tink","Glass"])

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        try FileManager.default.createDirectory(at:folder, withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:folder) }
        let file = folder.appendingPathComponent("items.json")
        let old = TodoItem(id:UUID(), title:"读书", isCompleted:false, createdAt:date(1,12), dayKey:"2001-01-01", dueAt:wake)
        try JSONEncoder().encode([old]).write(to:file)
        let store = TodoStore(fileURL:file)
        precondition(store.carryCount == 1 && store.visibleItems.isEmpty)
        store.carryForward()
        store.carryForward()
        let loaded = TodoStore(fileURL:file)
        precondition(loaded.carryCount == 0 && loaded.visibleItems.count == 1)
        precondition(loaded.items[0].id == old.id && loaded.items[0].dueAt == wake)
        let strike = FrogStrikeFrame(itemID:old.id,lineStart:CGPoint(x:10,y:14),lineEnd:CGPoint(x:110,y:14),progress:0.6)
        precondition(strike.currentTip == CGPoint(x:70,y:14))
        var jumps = 0
        var raised = false
        for frame in 0...624 {
            let pose = FocusCelebrationState(time:Double(frame)/120,label:"")
            guard pose.dancing else { continue }
            if pose.opening > 0.9 && !raised { jumps += 1 }
            raised = pose.opening > 0.9
            for side: CGFloat in [-1,1] {
                let leg = pose.leg(side)
                let arm = pose.arm(side)
                precondition(leg.tip.y <= WaterBreak.floorY - 6.99)
                precondition(abs(hypot(arm.tip.x - arm.root.x, arm.tip.y - arm.root.y) - WaterBreak.armLength) < 0.001)
                if raised { precondition(arm.tip.y < pose.head.y && abs(leg.tip.x - pose.hip.x) > 52) }
            }
        }
        precondition(jumps == 9)
        precondition(FocusCelebrationState(time:1.5,label:"",reduced:true).transition.active == 0)

        // Feature 1: Non-notched screen two-mode collapsed behavior & draggable head clamping
        let prefSuite = "non-notch-tests-" + UUID().uuidString
        let testDefaults = UserDefaults(suiteName: prefSuite)!
        defer { testDefaults.removePersistentDomain(forName: prefSuite) }
        precondition(NonNotchCollapsedStyle.load(from: testDefaults) == .hidden)
        precondition(NonNotchCollapsedStyle.loadHeadFraction(from: testDefaults) == 0.5)
        NonNotchCollapsedStyle.floatingHead.save(to: testDefaults)
        NonNotchCollapsedStyle.saveHeadFraction(0.82, to: testDefaults)
        precondition(NonNotchCollapsedStyle.load(from: testDefaults) == .floatingHead)
        precondition(abs(NonNotchCollapsedStyle.loadHeadFraction(from: testDefaults) - 0.82) < 0.001)
        let nonNotchHidden = NotchMetrics(screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                                          centerX: 960, camera: CGSize(width: 190, height: 24),
                                          roomSize: .regular, hasPhysicalNotch: false,
                                          collapsedStyle: .hidden, headFraction: 0.5)
        precondition(nonNotchHidden.hidesCollapsedBar)
        precondition(nonNotchHidden.look(for: .closed).size.height <= 2)
        precondition(nonNotchHidden.topEdgeTriggerRect.contains(CGPoint(x: 960, y: 1079)))
        precondition(!nonNotchHidden.topEdgeTriggerRect.contains(CGPoint(x: 960, y: 1060)))
        let nonNotchHead = NotchMetrics(screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                                        centerX: 960, camera: CGSize(width: 190, height: 24),
                                        roomSize: .regular, hasPhysicalNotch: false,
                                        collapsedStyle: .floatingHead, headFraction: 1.0)
        precondition(nonNotchHead.floatingHeadFrame.maxX <= 1920 - NotchMetrics.floatingHeadMargin + 0.5)
        precondition(abs(nonNotchHead.headFraction(forOriginX: nonNotchHead.floatingHeadFrame.minX) - 1.0) < 0.01)

        // Feature 2: Auto-expand instant dismiss shortcut defaults, presets & persistence
        let defaultShortcut = DismissShortcut.load(from: testDefaults)
        precondition(defaultShortcut.preset == .escAndSpace && defaultShortcut.bindings.count == 2)
        precondition(defaultShortcut.bindings.contains { $0.keyCode == 53 && $0.modifiers == 0 })
        precondition(defaultShortcut.bindings.contains { $0.keyCode == 49 && $0.modifiers == 0 })
        let customShortcut = DismissShortcut(preset: .custom, customKeyCode: 40, customModifiers: 2048, customLabel: "⌥K")
        customShortcut.save(to: testDefaults)
        let restoredShortcut = DismissShortcut.load(from: testDefaults)
        precondition(restoredShortcut == customShortcut && restoredShortcut.displayTitle == "⌥K")
        let offShortcut = DismissShortcut(preset: .disabled)
        precondition(!offShortcut.isEnabled && offShortcut.bindings.isEmpty)

        print("PASS sleep windows, early wake, reminder restart, focus, short break, overtime, carry-over, 9 jumps, non-notch modes and dismiss shortcut")
    }
}
