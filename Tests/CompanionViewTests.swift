import AppKit

@main struct CompanionViewTests {
    @MainActor static func main() throws {
        precondition(ReminderManager.presets == [5, 15, 30, 60])
        if CommandLine.arguments.contains("--check-english") {
            precondition(AppLanguage.current == .english)
            precondition(SettingsTab.general.title == "General")
            precondition(SettingsTab.updates.title == "Updates")
            precondition(ReminderConfirmationState(kind: .water, elapsed: 1, dismissElapsed: nil).text == "Had some water?")
            precondition(WeatherMode.automatic.title == "Live Weather")
        } else {
            let suite = "language-tests-" + UUID().uuidString
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            precondition(AppLanguage.preferred(in: defaults) == .simplifiedChinese)
            AppLanguage.english.save(in: defaults)
            precondition(AppLanguage.preferred(in: UserDefaults(suiteName: suite)!) == .english)
            AppLanguage.simplifiedChinese.save(in: defaults)
            precondition(AppLanguage.preferred(in: defaults) == .simplifiedChinese)
        }
        let artwork = try RoomArtwork(
            studyRoom: URL(fileURLWithPath:"Art/Scenes/奶蛙小房间-双状态概念稿.png"),
            frog: URL(fileURLWithPath:"Art/Characters/naifrog/references/奶蛙-低像素角色小样.png"))
        let settings = IdleSettingsView(frame:.zero)
        let toggles = settings.subviews.compactMap { $0 as? CompactToggleSwitch }
        let fields = settings.subviews.compactMap { $0 as? NotchTextField }
        var prefs = IdlePreferences()
        settings.changed = { prefs = $0 }
        toggles[2].onToggle?(false)
        precondition(!fields[1].isEnabled && !prefs.sleepProtection)
        toggles[4].onToggle?(true)
        precondition(fields[1].isEnabled && prefs.automaticSleep && !prefs.enabled)
        fields[1].stringValue = "23：15"
        fields[1].onEditingChanged?(false)
        precondition(prefs.sleepStart == 1395)
        fields[2].stringValue = "23:15"
        fields[2].onEditingChanged?(false)
        precondition(prefs.sleepEnd == 480)
        for size in RoomSize.allCases {
            let metrics = NotchMetrics(screenFrame:CGRect(x:0,y:0,width:1440,height:900),
                                       centerX:720,camera:CGSize(width:190,height:37),roomSize:size)
            let room = RoomCanvas(metrics:metrics,artwork:artwork)
            room.isInteractive = true
            room.layout()
            let buttons = room.subviews.compactMap { $0 as? ClearActionButton }
            let bed = buttons.first { $0.accessibilityLabel() == tr("小床，上床睡觉或唤醒奶蛙", "Bed · Put Naifrog to sleep or wake it up") }!
            let water = buttons.first { $0.accessibilityLabel() == tr("饮水机，喝水", "Water cooler · Take a sip") }!
            precondition(bed.isEnabled && water.isEnabled)
            room.focusCelebration = .init(time:1.2,label:"专注 30 分钟完成 · 点这里查看关联待办")
            room.layout()
            precondition(!bed.isEnabled && !water.isEnabled)
            let badge = buttons.first { !$0.isHidden && $0.isEnabled && $0.toolTip == tr("打开专注时长", "Open Focus Timer") }!
            precondition(room.bounds.contains(badge.frame))
            var opened = false
            room.onDesk = { opened = true }
            _ = badge.target?.perform(badge.action!, with:badge)
            precondition(opened)
            room.focusCelebration = nil
            precondition(bed.isEnabled && water.isEnabled)
            let actor = buttons.first { $0.accessibilityLabel() == tr("奶蛙","Naifrog") }!
            let chair = buttons.first { $0.accessibilityLabel() == tr("回到座位","Back to seat") }!
            room.displayRoam(nil,interactive:true,question:0.46)
            let bubble = buttons.first { $0.accessibilityLabel() == tr("离开座位","Leave seat") }!
            precondition(!actor.isHidden && chair.isHidden && !bubble.isHidden)
            for x in [361.0, 656, 960 + room.currentGapUnits, 1170 + room.currentGapUnits] {
                var pose = WanderPose(.rest,0)
                pose.x = x
                room.displayRoam(.standing(pose),interactive:true,question:0.46)
                precondition(!actor.isHidden && !chair.isHidden && !bubble.isHidden)
                precondition(room.bounds.contains(bubble.frame) && !actor.frame.intersects(bubble.frame))
                precondition(bubble.accessibilityLabel() == tr("回到座位","Back to seat"))
                precondition(actor.frame.contains(room.roomLayout.fullRoomPoint(CGPoint(x:x,y:150))))
            }
            room.displayRoam(.chair(WaterBreak(at:9.4)),interactive:false,question:nil)
            precondition(actor.isHidden && chair.isHidden && bubble.isHidden && !water.isEnabled)
            room.displayRoam(nil,interactive:true,question:nil)
            precondition(!actor.isHidden && chair.isHidden && bubble.isHidden && water.isEnabled)
            room.isInteractive = false
            precondition(!room.windowPainter.isAnimating)
            // Task 4: desk lamp levels & music headphones state
            precondition(WindowPainter.lampLevel(for: WindowScene(light: .day, sky: .clear)) == 0)
            precondition(WindowPainter.lampLevel(for: WindowScene(light: .day, sky: .rain)) > 0.7)
            precondition(WindowPainter.lampLevel(for: WindowScene(light: .dusk, sky: .clear)) > 0.5)
            precondition(WindowPainter.lampLevel(for: WindowScene(light: .night, sky: .clear)) == 1.0)
            room.musicState = true
            precondition(room.isMusicPlaying)
            room.musicState = false
            precondition(!room.isMusicPlaying)
            room.musicState = nil
            for theme in AppTheme.allCases {
                for hasNotch in [true, false] {
                    let general = SettingsView(frame: CGRect(x: 0, y: 0, width: size.canvas.width - 24,
                                                             height: size.canvas.height - 37))
                    general.update(theme: theme, allowOvertimeFlow: false, pinned: false,
                                   opensOnHover: true, roomSize: size,
                                   hasPhysicalNotch: hasNotch, collapsedStyle: .hidden,
                                   dismissShortcut: .default)
                    general.layout()
                    let pane = general.subviews[1].subviews[0]
                    pane.layout()
                    let visibleControls = pane.subviews.filter { !$0.isHidden }
                    for (idx, view) in visibleControls.enumerated() {
                        precondition(pane.bounds.contains(view.frame),
                                     "Control out of bounds in GeneralSettingsPane (size=\(size), hasNotch=\(hasNotch))")
                        for other in visibleControls.dropFirst(idx + 1) {
                            precondition(!view.frame.intersects(other.frame),
                                         "Control overlap in GeneralSettingsPane (size=\(size), hasNotch=\(hasNotch))")
                        }
                    }
                    let language = pane.subviews.compactMap { $0 as? StyledPillButton }
                        .filter { AppLanguage.allCases.map(\.title).contains($0.titleText) }
                    precondition(language.count == 2)
                    precondition(language.allSatisfy { pane.bounds.contains($0.frame) })
                    precondition(!language[0].frame.intersects(language[1].frame))
                    var selected: AppLanguage?
                    general.onLanguageSelected = { selected = $0 }
                    language.first(where: { $0.titleText == AppLanguage.english.title })?.onClick?()
                    precondition(selected == .english)
                    if !hasNotch {
                        var chosenStyle: NonNotchCollapsedStyle?
                        general.onSelectCollapsedStyle = { chosenStyle = $0 }
                        let headBtn = pane.subviews.compactMap { $0 as? StyledPillButton }
                            .first { $0.titleText == NonNotchCollapsedStyle.floatingHead.title }!
                        headBtn.onClick?()
                        precondition(chosenStyle == .floatingHead)
                    }
                }
                settings.frame = CGRect(x:0,y:0,width:size.canvas.width - 24 - (size == .compact ? 102 : 112),
                                        height:size.canvas.height - 37)
                settings.update(prefs,theme:theme)
                settings.layout()
                for (index,view) in settings.subviews.enumerated() {
                    precondition(settings.bounds.contains(view.frame))
                    for other in settings.subviews.dropFirst(index+1) { precondition(!view.frame.intersects(other.frame)) }
                }
                let weatherPane = WeatherSettingsView(frame: settings.frame)
                let rainSuite = "weather-view-" + UUID().uuidString
                let rainDefs = UserDefaults(suiteName: rainSuite)!
                defer { rainDefs.removePersistentDomain(forName: rainSuite) }
                let rainCtrl = RainAmbienceController(defaults: rainDefs)
                rainCtrl.audioEnabled = false
                weatherPane.rainAmbience = rainCtrl
                weatherPane.update(theme: theme, display: WeatherDisplay(scene: WindowScene(light: .day, sky: .rain),
                                                                         headline: "上海 · 雨 · 18°C", outlook: "14时 🌧 → 16时 ⛅",
                                                                         needsCity: false, showHint: false))
                weatherPane.layout()
                let weatherControls = weatherPane.subviews.filter { !$0.isHidden }
                for (index, view) in weatherControls.enumerated() {
                    precondition(weatherPane.bounds.contains(view.frame),
                                 "WeatherSettingsView control out of bounds (size=\(size), theme=\(theme))")
                    for other in weatherControls.dropFirst(index + 1) {
                        precondition(!view.frame.intersects(other.frame),
                                     "WeatherSettingsView control overlap (size=\(size), theme=\(theme))")
                    }
                }
            }
        }
        let runner = FrogStrikeOverlayView(frame:CGRect(x:0,y:0,width:250,height:32))
        precondition(runner.hitTest(CGPoint(x:120,y:16)) == nil)
        let bitmap = CGContext(data:nil,width:1000,height:128,bitsPerComponent:8,bytesPerRow:0,
                               space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        bitmap.translateBy(x:0,y:128)
        bitmap.scaleBy(x:4,y:-4)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext:bitmap,flipped:true)
        NSColor.hex(0x292824).setFill()
        runner.bounds.fill()
        let title = "整理数据，写完今天的实验记录"
        drawPanelLabel(title,in:CGRect(x:29,y:9,width:207,height:17),color:.white,size:11.2)
        let frame = FrogStrikeFrame(itemID:UUID(),lineStart:CGPoint(x:29,y:16),lineEnd:CGPoint(x:175,y:16),progress:0.65)
        runner.activeFrames = [frame]
        runner.accentColor.setFill()
        CGRect(x:29,y:15.2,width:frame.currentTip.x-29,height:1.6).fill()
        runner.draw(runner.bounds)
        NSGraphicsContext.restoreGraphicsState()
        let data = NSBitmapImageRep(cgImage:bitmap.makeImage()!).representation(using:.png,properties:[:])!
        try data.write(to:URL(fileURLWithPath:"build/runner.png"))

        // End-to-end NotchController free roam, return, bed, sleep, reminder and system suspend tests.
        if let screen = NotchController.preferredScreen() {
            let ctrlSuite = "controller-roam-" + UUID().uuidString
            let ctrlDefaults = UserDefaults(suiteName: ctrlSuite)!
            let todoDir = FileManager.default.temporaryDirectory.appendingPathComponent(ctrlSuite)
            try FileManager.default.createDirectory(at: todoDir, withIntermediateDirectories: true)
            defer {
                ctrlDefaults.removePersistentDomain(forName: ctrlSuite)
                try? FileManager.default.removeItem(at: todoDir)
            }
            let controller = NotchController(screen: screen, artwork: artwork, roomSize: .regular,
                                             opensOnHover: true, defaults: ctrlDefaults,
                                             todoFileURL: todoDir.appendingPathComponent("todos.json"))
            defer { controller.stop() }
            controller.startAgenda()
            controller.reminderManager.setInterval(30, for: .water)
            controller.reminderManager.setEnabled(true, for: .water)
            controller.reminderManager.setEnabled(false, for: .exercise)
            controller.reminderManager.deferTrigger(for: .water, by: 5)
            var idlePrefs = IdlePreferences()
            idlePrefs.enabled = true
            idlePrefs.minutes = 5
            idlePrefs.automaticSleep = false
            controller.idle.configure(idlePrefs)

            func leaveAndSettleToWait() {
                controller.openPage(.room)
                controller.askSeat()
                controller.chooseSeat()
                precondition(controller.roam.away && controller.roam.motion?.action == .leaving)
                controller.selectPage(.focus)
                precondition(controller.roam.away && controller.roam.enabled && controller.roam.motion?.action == .wait)
                controller.openPage(.room)
            }

            // 1. Return to seat -> collapse mid-walk: settles immediately & restarts timers full interval.
            leaveAndSettleToWait()
            precondition(controller.reminderManager.away && controller.idle.away)
            precondition(controller.reminderManager.remainingSeconds(for: .water) == nil)
            controller.chooseSeat()
            precondition(controller.roam.motion?.action == .returning && controller.roam.away)
            // Rapid duplicate clicks on seat or bed during returning must be ignored.
            controller.chooseSeat()
            controller.handleBedClick()
            precondition(controller.roam.motion?.action == .returning)
            controller.closeRoom()
            precondition(!controller.roam.away && controller.sleepStage == nil)
            precondition(!controller.reminderManager.away && !controller.reminderManager.sleeping && !controller.idle.away)
            precondition((controller.reminderManager.remainingSeconds(for: .water) ?? 0) > 1795)
            precondition(controller.reminderManager.remainingSeconds(for: .exercise) == nil)

            // 2. Return to seat -> switch page mid-walk: settles immediately & restarts timers.
            leaveAndSettleToWait()
            controller.chooseSeat()
            precondition(controller.roam.motion?.action == .returning)
            controller.selectPage(.reminders)
            precondition(!controller.roam.away && !controller.reminderManager.away && !controller.idle.away)
            precondition((controller.reminderManager.remainingSeconds(for: .water) ?? 0) > 1795)

            // 3. Go to bed while roaming -> collapse mid-walk: enters sleepLoop reliably.
            leaveAndSettleToWait()
            controller.handleBedClick()
            precondition(controller.roam.motion?.action == .bed && controller.roam.away)
            // Rapid clicks on chair or bed while heading to bed must be ignored.
            controller.chooseSeat()
            controller.handleBedClick()
            precondition(controller.roam.motion?.action == .bed)
            controller.closeRoom()
            precondition(!controller.roam.away && controller.sleepStage == .sleepLoop)
            precondition(!controller.reminderManager.away && controller.reminderManager.sleeping && controller.idle.away)
            precondition(controller.reminderManager.remainingSeconds(for: .water) == nil)
            // Re-open room, click bed to wake -> switch page mid-wakeup: settles to seated & restarts timers.
            controller.openPage(.room)
            controller.handleBedClick()
            precondition(controller.sleepStage == .wakeUpToChair)
            controller.selectPage(.reminders)
            precondition(controller.sleepStage == nil && !controller.reminderManager.sleeping && !controller.idle.away)
            precondition((controller.reminderManager.remainingSeconds(for: .water) ?? 0) > 1795)

            // 4. Go to bed while roaming -> switch page mid-walk: enters sleepLoop reliably.
            leaveAndSettleToWait()
            controller.handleBedClick()
            precondition(controller.roam.motion?.action == .bed)
            controller.selectPage(.focus)
            precondition(!controller.roam.away && controller.sleepStage == .sleepLoop)
            precondition(controller.reminderManager.sleeping && controller.idle.away)
            controller.openPage(.room)
            controller.handleBedClick()
            controller.closeRoom()
            precondition(controller.sleepStage == nil && !controller.reminderManager.sleeping && !controller.idle.away)

            // 5. Ordinary free roam stays paused across hide & page switch with position preserved.
            leaveAndSettleToWait()
            let savedPos = controller.roam.position
            let savedAction = controller.roam.motion?.action
            controller.closeRoom()
            precondition(controller.roam.away && controller.roam.position == savedPos && controller.roam.motion?.action == savedAction)
            precondition(controller.reminderManager.away && controller.idle.away)
            controller.openPage(.room)
            controller.selectPage(.focus)
            precondition(controller.roam.away && controller.roam.position == savedPos && controller.roam.motion?.action == savedAction)

            // 6. System sleep/suspend settles committed return & bed transitions, preserves ordinary roam.
            controller.openPage(.room)
            controller.setSuspended(true)
            precondition(controller.roam.away && controller.roam.position == savedPos)
            controller.setSuspended(false)
            controller.chooseSeat()
            precondition(controller.roam.motion?.action == .returning)
            controller.setSuspended(true)
            precondition(!controller.roam.away && !controller.reminderManager.away && !controller.idle.away)
            controller.setSuspended(false)

            leaveAndSettleToWait()
            controller.handleBedClick()
            precondition(controller.roam.motion?.action == .bed)
            controller.setSuspended(true)
            precondition(!controller.roam.away && controller.sleepStage == .sleepLoop && controller.reminderManager.sleeping && controller.idle.away)
            controller.setSuspended(false)
            precondition(controller.sleepStage == .sleepLoop)
            controller.openPage(.room)
            controller.handleBedClick()
            controller.closeRoom()
            precondition(controller.sleepStage == nil && !controller.reminderManager.sleeping)

            // 7. Automatic bedtime arrival while roaming + instant dismiss mid-walk settles into sleepLoop & auto-wakes.
            let cal = Calendar.current
            let nowMinute = cal.component(.hour, from: Date()) * 60 + cal.component(.minute, from: Date())
            var autoPrefs = idlePrefs
            autoPrefs.automaticSleep = true
            autoPrefs.sleepStart = (nowMinute + 1430) % 1440
            autoPrefs.sleepEnd = (nowMinute + 60) % 1440
            controller.idle.configure(autoPrefs)
            leaveAndSettleToWait()
            controller.reconcileSleep(quietly: false)
            precondition(controller.roam.motion?.action == .bed)
            controller.dismissAutoExpanded()
            precondition(controller.phase == .closed && !controller.roam.away && controller.sleepStage == .sleepLoop)
            precondition(controller.reminderManager.sleeping && controller.idle.away)
            // Shift sleep schedule outside current time -> reconcileSleep wakes frog cleanly and restores timers.
            autoPrefs.sleepStart = (nowMinute + 120) % 1440
            autoPrefs.sleepEnd = (nowMinute + 180) % 1440
            controller.idle.configure(autoPrefs)
            controller.reconcileSleep(quietly: true)
            precondition(controller.sleepStage == nil && !controller.reminderManager.sleeping && !controller.idle.away)
            precondition((controller.reminderManager.remainingSeconds(for: .water) ?? 0) > 1795)

            // 8. Focus completion after hidden return settlement triggers celebration without stalling.
            leaveAndSettleToWait()
            controller.chooseSeat()
            controller.selectPage(.focus)
            precondition(!controller.roam.away && !controller.reminderManager.away)
            controller.previewCelebration()
            precondition(controller.phase == .open)
            controller.closeRoom()

            print("PASS NotchController roam/return/bed/sleep/suspend/bedtime integration checks")
        } else {
            print("NOTE no NSScreen available in headless test session")
        }

        print("PASS companion preferences, layout, celebration exclusivity, free roam settlement and desk hot spot across all room sizes")
    }
}
