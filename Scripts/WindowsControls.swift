import AppKit

// Export the actual control skins and their logical bounds together. Windows owns
// input, accessibility, timers and persistence; no AppKit or user data at runtime.
@MainActor final class WindowsControls {
    let root: URL
    var boxes = [String:[Double]]()
    var prefix = ""
    let language = AppLanguage.current == .english ? "en" : "zh"

    init(root: URL) { self.root = root }

    func record(_ key: String, _ r: CGRect) {
        precondition(r.width > 0 && r.height > 0, key)
        boxes[key] = [r.minX,r.minY,r.width,r.height]
    }

    func render(_ key: String, _ view: NSView, height: CGFloat? = nil,
                skipping excluded: [NSView] = []) throws {
        try autoreleasepool {
            let width = Int(ceil(view.bounds.width * 2))
            let h = Int(ceil((height ?? view.bounds.height) * 2))
            let c = CGContext(data:nil,width:width,height:h,bitsPerComponent:8,bytesPerRow:0,
                              space:CGColorSpace(name:CGColorSpace.sRGB)!,
                              bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.translateBy(x:0,y:CGFloat(h))
            c.scaleBy(x:2,y:-2)
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(cgContext:c,flipped:true)
            @MainActor func draw(_ v:NSView) {
                v.layout()
                v.draw(v.bounds)
                for child in v.subviews where !child.isHidden && !excluded.contains(child) {
                    if !v.bounds.intersects(child.frame) { continue }
                    c.saveGState()
                    c.translateBy(x:child.frame.minX,y:child.frame.minY)
                    draw(child)
                    c.restoreGState()
                }
            }
            draw(view)
            let png = NSBitmapImageRep(cgImage:c.makeImage()!).representation(using:.png,properties:[:])!
            try png.write(to:root.appendingPathComponent(prefix + key + ".png"))
        }
    }

    func controls(_ key: String, _ items: [String:NSView]) {
        for (id,v) in items where !v.isHidden { record(key+"."+id,v.frame) }
    }

    func export(art: RoomArtwork, metrics: NotchMetrics) throws {
        let suite = "naifrog.art."+UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let tasks = TodoStore(fileURL:root.appendingPathComponent(suite))
        let timer = FocusTimer(defaults:defaults,playSound:{ _ in })
        let focus = FocusView(timer:timer,todoStore:tasks,frogImage:art.head)
        let settings = SettingsView(frame:.zero)
        let manager = ReminderManager(defaults:defaults)
        let reminders = RemindersView(manager:manager)
        let todo = TodoView(todoStore:tasks,calendarBridge:CalendarBridge(defaults:defaults),frogImage:art.head)
        let host = NotchContainerView(metrics:metrics,artwork:art,focusView:focus,todoView:todo,
                                      remindersView:reminders,settingsView:settings)
        host.look = metrics.look(for:.open)
        let room = host.roomView
        if language == "zh" {
            let head = MusicHeadView(head:art.head)
            head.frame = CGRect(x:0,y:0,width:28,height:28)
            head.setState(false)
            try render("music-head",head)
            let strike = FrogStrikeOverlayView(frame:CGRect(x:0,y:0,width:30,height:30))
            for i in 0..<34 {
                let from = CGPoint(x:15-i*2,y:15)
                strike.activeFrames = [.init(itemID:UUID(),lineStart:from,lineEnd:CGPoint(x:15+i*2,y:15),progress:0.5)]
                try render("strike"+String(i),strike)
            }
        }
        for theme in AppTheme.allCases {
            let dark = theme == .darkNotch
            prefix = (dark ? "dark" : "light") + language + "-"
            if !dark {
                let paper = PaperView(frame:CGRect(x:0,y:0,width:536,height:204))
                try render("paper",paper)
            }
            host.theme = theme
            host.layout()
            let pages: [(String,NotchPage)] = [("home",.room),("focus",.focus),("tasks",.todo),
                                              ("reminders",.reminders),("music",.music),("settings",.settings)]
            for (name,page) in pages {
                host.activePage = page
                host.layout()
                // Draw only the top strip. Its buttons are individually addressable
                // and keep the same frames even when the underlying room changes.
                try render("nav-"+name,host.exportHeader,height:32,
                           skipping:host.exportHeader.subviews.filter { $0.frame.minY >= 32 })
                controls("nav-"+name,host.exportNavigation)
            }
            host.activePage = .room
            host.collapsedFocusActive = true
            host.hasActiveReminders = true
            room.musicState = true
            host.activePage = .room
            host.layout()
            for id in ["music","focus","reminders"] { try render("lit-"+id,host.exportNavigation[id]!) }
            record("clock",host.exportNavigation["clock"]!.frame)
            room.musicState = nil
            host.collapsedFocusActive = false
            host.hasActiveReminders = false
            room.isInteractive = true
            room.reminderConfirmation = .init(kind:.water,elapsed:1,dismissElapsed:nil)
            room.layout()
            for (key,v) in room.exportTargets { record("room."+key,v.frame.offsetBy(dx:0,dy:-32)) }
            room.reminderConfirmation = .init(kind:.exercise,elapsed:1,dismissElapsed:nil)
            room.layout()
            record("room.okMove",room.exportTargets["ok"]!.frame.offsetBy(dx:0,dy:-32))
            room.reminderConfirmation = nil
            room.isInteractive = false
            host.activePage = .music
            host.layout()
            host.musicView.theme = theme
            host.musicView.update(nil)
            try render("music-empty",host.musicView,skipping:host.musicView.subviews)
            host.activePage = .settings
            host.layout()
            settings.update(theme:theme,allowOvertimeFlow:false,pinned:false,opensOnHover:true,
                            roomSize:.regular,hasPhysicalNotch:false)
            settings.layout()
            for (tab,name) in zip(SettingsTab.allCases,["settings","weather","calendar","routine","updates"]) {
                settings.selectTab(tab)
                try render("side-"+name,settings.exportSidebar)
                record("side."+name,settings.exportSidebar.subviews[tab.rawValue].frame)
            }
            settings.selectTab(.general)
            let general = settings.exportGeneral
            general.layout()
            let prefs = settings.exportPreferences
            controls("general",prefs)
            let dynamic = ["pin","hover","flow","shortcut","512","560","640","hidden","head"]
            try render("general",general,skipping:dynamic.map { prefs[$0]! })
            for state in [false,true] {
                for id in ["pin","hover","flow"] {
                    let toggle = prefs[id] as! CompactToggleSwitch
                    toggle.isOn = state
                    try render(id+(state ? "-on" : "-off"),toggle)
                }
            }
            for (size,id) in zip(RoomSize.allCases,["512","560","640"]) {
                settings.update(theme:theme,allowOvertimeFlow:false,pinned:false,opensOnHover:true,
                                roomSize:size,hasPhysicalNotch:false,collapsedStyle:size == .large ? .floatingHead : .hidden)
                for option in ["512","560","640","hidden","head"] {
                    let enabled = option == id || option == (size == .large ? "head" : "hidden")
                    try render(option+(enabled ? "-on" : "-off"),prefs[option]!)
                }
            }
            let idle = settings.idleSettings
            idle.update(IdlePreferences(),theme:theme)
            idle.layout()
            controls("routine",idle.exportControls)
            try render("routine",idle,skipping:Array(idle.exportControls.values))
            host.activePage = .focus
            host.layout()
            focus.applyTheme(theme)
            for value in [1] + FocusTimer.presets {
                timer.setMinutes(value)
                focus.reload()
                focus.layout()
                let items = focus.exportControls
                controls("focus",items)
                try render("focus"+String(value),focus,skipping:[items["dial"]!,items["task"]!])
            }
            if language == "zh" {
                for value in 1...FocusTimer.maxMinutes {
                    timer.setMinutes(value)
                    focus.reload()
                    try render("dial-focus-\(value)",focus.exportControls["dial"]!)
                }
            }
            timer.start()
            focus.reload()
            focus.layout()
            controls("active",focus.exportControls)
            timer.cancel()
            host.activePage = .reminders
            host.layout()
            reminders.applyTheme(theme)
            for (kind,name) in [(ReminderKind.water,"water"),(.exercise,"move")] {
                reminders.exportSelection(kind)
                if language == "zh" && (dark || name == "water") {
                    for on in dark ? [false,true] : [true] {
                        manager.setEnabled(on,for:kind)
                        for value in 1...ReminderManager.maxMinutes {
                            manager.setInterval(value,for:kind)
                            reminders.reload()
                            reminders.layout()
                            try render("dial-\(name)-\(on ? "on" : "off")-\(value)",reminders.exportControls["dial"]!)
                        }
                    }
                    manager.setEnabled(false,for:kind)
                }
                for value in [1] + ReminderManager.presets {
                    manager.setInterval(value,for:kind)
                    reminders.reload()
                    reminders.layout()
                    let items = reminders.exportControls
                    controls("reminders",items)
                    var skip = [items["dial"]!]
                    for id in ["water","move"] {
                        let card = items[id]!
                        card.layout()
                        let toggle = card.subviews.compactMap { $0 as? CompactToggleSwitch }.first!
                        skip.append(toggle)
                        record("toggle."+id,toggle.frame.offsetBy(dx:card.frame.minX,dy:card.frame.minY))
                        if value == 1 {
                            for on in [false,true] {
                                toggle.isOn = on
                                try render("toggle-"+id+(on ? "-on" : "-off"),toggle)
                            }
                        }
                    }
                    try render(name+String(value),reminders,skipping:skip)
                }
            }
            try JSONEncoder().encode(boxes).write(to:root.appendingPathComponent(prefix+"layout.json"))
            boxes.removeAll()
        }
    }
}

private final class PaperView: FlippedView {
    override func draw(_ dirtyRect: NSRect) { PaperAppearance.draw(in:bounds) }
}
