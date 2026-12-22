import AppKit
import Sparkle

@main
struct NaifrogApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate, UpdateService, @preconcurrency SPUStandardUserDriverDelegate {
    private lazy var updates = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: self)
    private var updatePanel: NSPanel?
    var automaticChecks: Bool {
        get { updates.updater.automaticallyChecksForUpdates }
        set { updates.updater.automaticallyChecksForUpdates = newValue }
    }

    @objc func checkNow() {
        dismissUpdate()
        NSApp.activate(ignoringOtherApps: true)
        updates.checkForUpdates(nil)
    }

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem,
                                                               andInImmediateFocus immediateFocus: Bool) -> Bool {
        false
    }

    func standardUserDriverWillHandleShowingUpdate(_ handle: Bool, forUpdate update: SUAppcastItem,
                                                    state: SPUUserUpdateState) {
        guard !handle, !state.userInitiated, let screen = NotchController.preferredScreen() else { return }
        statusItem?.button?.title = " •"
        let panel = NSPanel(contentRect: NSRect(x: screen.frame.midX - 164, y: screen.visibleFrame.maxY - 118,
                                                width: 328, height: 108),
                            styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        let card = NSVisualEffectView(frame: panel.contentView!.bounds)
        card.material = .popover
        card.state = .active
        card.wantsLayer = true
        card.layer?.cornerRadius = 16
        card.layer?.masksToBounds = true
        panel.contentView = card
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.frame = NSRect(x: 12, y: 40, width: 56, height: 56)
        let title = NSTextField(labelWithString: tr("我又学会新东西啦！", "I've learned something new!"))
        title.font = .boldSystemFont(ofSize: 15)
        title.frame = NSRect(x: 76, y: 68, width: 248, height: 22)
        let version = NSTextField(labelWithString: tr("奶蛙", "Naifrog") + "  v" + update.displayVersionString)
        version.frame = NSRect(x: 76, y: 46, width: 240, height: 20)
        let later = NSButton(title: tr("稍后再说", "Later"), target: self, action: #selector(dismissUpdate))
        let show = NSButton(title: tr("查看更新", "View Update"), target: self, action: #selector(checkNow))
        later.frame = NSRect(x: 58, y: 7, width: 120, height: 33)
        show.frame = NSRect(x: 178, y: 7, width: 140, height: 33)
        for view in [icon, title, version, later, show] as [NSView] { card.addSubview(view) }
        updatePanel = panel
        panel.orderFrontRegardless()
    }

    @objc private func dismissUpdate() {
        updatePanel?.orderOut(nil)
        updatePanel = nil
        statusItem?.button?.title = ""
    }

    func standardUserDriverWillFinishUpdateSession() { dismissUpdate() }

    private var controller: NotchController?
    private var statusItem: NSStatusItem?
    private var hoverItem: NSMenuItem?
    private var pinItem: NSMenuItem?
    private var sizeItems: [RoomSize: NSMenuItem] = [:]
    private var themeItems: [AppTheme: NSMenuItem] = [:]
    private let preferences = UserDefaults.standard

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            let artwork = try RoomArtwork(bundle: .main)
            guard let screen = NotchController.preferredScreen() else { throw LaunchError.noScreen }
            preferences.register(defaults: ["roomSize": RoomSize.regular.rawValue, "opensOnHover": true])
            let size = RoomSize(rawValue: preferences.string(forKey: "roomSize") ?? "") ?? .regular
            let notch = NotchController(screen: screen, artwork: artwork, roomSize: size,
                                        opensOnHover: preferences.bool(forKey: "opensOnHover"))
            notch.onStateChange = { [weak self] in self?.updateChecks() }
            notch.onLanguageSelected = { [weak self] in self?.selectLanguage($0) }
            controller = notch
            UpdatePane.service = self
            updates.startUpdater()
            installMenu()
            notch.start()
            if CommandLine.arguments.contains("--language-settings") {
                notch.openPage(.settings)
            }
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = tr("奶蛙小屋无法启动", "Naifrog couldn't open")
            alert.informativeText = tr("请确认显示器已连接，且应用资源完整。\n\(error)", "Check your display connection and app files.\n\(error)")
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
            NSApp.terminate(nil)
        }
    }

    func applicationWillTerminate(_ notification: Notification) { controller?.stop() }

    private func selectLanguage(_ language: AppLanguage) {
        language.save()
        guard language != .current else { return }

        let alert = NSAlert()
        alert.messageText = tr("重启奶蛙以切换语言", "Restart Naifrog to switch languages")
        if controller?.focusTimer.state.isActive == true {
            alert.informativeText = tr("当前专注或休息计时将在退出时结束。可以结束计时后再重启。",
                                       "Quitting ends the current focus or break timer. You can restart after it finishes.")
        } else {
            alert.informativeText = tr("语言选择已保存，将在重新打开时生效。", "Your selection is saved and will take effect when Naifrog reopens.")
        }
        alert.addButton(withTitle: tr("稍后", "Later"))
        alert.addButton(withTitle: tr("立即重启", "Restart Now"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertSecondButtonReturn else { return }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = ["--language-settings"]
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            DispatchQueue.main.async {
                if error == nil {
                    NSApp.terminate(nil)
                } else {
                    let retry = NSAlert()
                    retry.messageText = tr("无法自动重启奶蛙", "Naifrog couldn't restart")
                    retry.informativeText = tr("请退出后重新打开奶蛙。", "Quit and reopen Naifrog to apply the language.")
                    retry.runModal()
                }
            }
        }
    }

    private func installMenu() {
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = status.button {
            button.title = ""
            button.image = Self.makeStatusBarIcon()
            button.imagePosition = .imageOnly
            button.toolTip = tr("奶蛙", "Naifrog")
            button.setAccessibilityLabel(tr("奶蛙", "Naifrog"))
        }
        let menu = NSMenu()
        menu.addItem(item(tr("展开或收起小屋", "Open or Close Room"), #selector(toggleRoom)))
        menu.addItem(item(tr("专注时长", "Focus Timer"), #selector(openFocus)))
        menu.addItem(item(tr("To-Do 与日历", "Tasks & Calendar"), #selector(openTodo)))
        menu.addItem(item(tr("事件提醒", "Reminders"), #selector(openReminders)))
        menu.addItem(item(tr("试播专注庆祝", "Preview Focus Celebration"), #selector(previewCelebration)))
        menu.addItem(item(tr("音乐控制", "Music Controls"), #selector(openMusic)))
        menu.addItem(item(tr("检查更新…", "Check for Updates…"), #selector(checkNow)))
        menu.addItem(item(tr("设置…", "Settings…"), #selector(openSettings)))
        menu.addItem(.separator())

        let hover = item(tr("悬停自动展开", "Open on hover"), #selector(toggleHover))
        hoverItem = hover
        menu.addItem(hover)
        let pin = item(tr("移开鼠标时保持展开", "Keep Room Open"), #selector(togglePin))
        pinItem = pin
        menu.addItem(pin)

        let themesMenu = NSMenu()
        for theme in AppTheme.allCases {
            let option = item(theme.title, #selector(chooseTheme(_:)))
            option.representedObject = theme.rawValue
            themeItems[theme] = option
            themesMenu.addItem(option)
        }
        let themeRoot = NSMenuItem(title: tr("界面主题", "Theme"), action: nil, keyEquivalent: "")
        themeRoot.submenu = themesMenu
        menu.addItem(themeRoot)

        let roomSizes = NSMenu()
        for size in RoomSize.allCases {
            let option = item("\(size.title)（\(Int(size.canvas.width)) × \(Int(size.canvas.height))）",
                              #selector(chooseSize(_:)))
            option.representedObject = size.rawValue
            sizeItems[size] = option
            roomSizes.addItem(option)
        }
        let size = NSMenuItem(title: tr("小屋大小", "Size"), action: nil, keyEquivalent: "")
        size.submenu = roomSizes
        menu.addItem(size)
        menu.addItem(.separator())
        menu.addItem(item(tr("退出奶蛙", "Quit Naifrog"), #selector(quit)))
        status.menu = menu
        statusItem = status
        updateChecks()
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func updateChecks() {
        guard let controller else { return }
        hoverItem?.state = controller.opensOnHover ? .on : .off
        pinItem?.state = controller.pinned ? .on : .off
        for (size, item) in sizeItems { item.state = size == controller.roomSize ? .on : .off }
        for (theme, item) in themeItems { item.state = theme == controller.appTheme ? .on : .off }
    }

    @objc private func toggleRoom() { controller?.toggleRoom() }
    @objc private func openFocus() { controller?.openPage(.focus) }
    @objc private func openTodo() { controller?.openPage(.todo) }
    @objc private func previewCelebration() { controller?.previewCelebration() }
    @objc private func openMusic() { controller?.openPage(.music) }
    @objc private func openReminders() { controller?.openPage(.reminders) }
    @objc private func openSettings() { controller?.openPage(.settings) }

    @objc private func toggleHover() {
        guard let controller else { return }
        controller.opensOnHover.toggle()
        preferences.set(controller.opensOnHover, forKey: "opensOnHover")
        updateChecks()
    }

    @objc private func togglePin() {
        controller?.pinned.toggle()
        updateChecks()
    }

    @objc private func chooseTheme(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let theme = AppTheme(rawValue: raw) else { return }
        controller?.appTheme = theme
        updateChecks()
    }

    @objc private func chooseSize(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let size = RoomSize(rawValue: raw) else { return }
        controller?.roomSize = size
        preferences.set(raw, forKey: "roomSize")
        updateChecks()
    }

    @objc private func quit() { NSApp.terminate(nil) }

    /// Vector template status bar icon: Line-art Version B ("惊鸿一瞥" side-eye naifrog head).
    private static func makeStatusBarIcon() -> NSImage {
        let size = NSSize(width: 21, height: 18)
        let image = NSImage(size: size, flipped: true) { rect in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            // Map SVG viewBox (14, 7, 90, 78) cleanly into 21x18pt with crisp optical centering
            let vbX: CGFloat = 14, vbY: CGFloat = 7, vbW: CGFloat = 90, vbH: CGFloat = 78
            let padX: CGFloat = 0.8, padY: CGFloat = 0.6
            let scale = min((rect.width - padX * 2) / vbW, (rect.height - padY * 2) / vbH)
            let drawW = vbW * scale
            let drawH = vbH * scale
            let offsetX = (rect.width - drawW) / 2 - vbX * scale
            let offsetY = (rect.height - drawH) / 2 - vbY * scale

            cg.saveGState()
            cg.translateBy(x: offsetX, y: offsetY)
            cg.scaleBy(x: scale, y: scale)
            cg.setStrokeColor(NSColor.black.cgColor)
            cg.setFillColor(NSColor.black.cgColor)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)

            // Outer 3/4 naifrog head, snout, protruding left eye & concave throat silhouette
            let outline = CGMutablePath()
            outline.move(to: CGPoint(x: 33.0, y: 80.0))
            outline.addCurve(to: CGPoint(x: 23.4, y: 54.0),
                             control1: CGPoint(x: 33.0, y: 67.5),
                             control2: CGPoint(x: 30.2, y: 59.8))
            outline.addCurve(to: CGPoint(x: 22.6, y: 46.8),
                             control1: CGPoint(x: 21.0, y: 52.0),
                             control2: CGPoint(x: 21.0, y: 49.8))
            outline.addLine(to: CGPoint(x: 24.2, y: 43.0))
            outline.addCurve(to: CGPoint(x: 28.4, y: 27.4),
                             control1: CGPoint(x: 20.8, y: 36.8),
                             control2: CGPoint(x: 22.4, y: 29.2))
            outline.addCurve(to: CGPoint(x: 60.5, y: 12.5),
                             control1: CGPoint(x: 34.8, y: 18.0),
                             control2: CGPoint(x: 46.8, y: 12.5))
            outline.addCurve(to: CGPoint(x: 98.5, y: 46.0),
                             control1: CGPoint(x: 80.5, y: 12.5),
                             control2: CGPoint(x: 95.5, y: 24.5))
            outline.addCurve(to: CGPoint(x: 99.2, y: 80.0),
                             control1: CGPoint(x: 99.8, y: 56.5),
                             control2: CGPoint(x: 99.8, y: 68.0))
            cg.addPath(outline)
            cg.setLineWidth(6.0)
            cg.strokePath()

            // Far left peeking dark eye pupil
            cg.saveGState()
            cg.translateBy(x: 26.0, y: 36.0)
            cg.rotate(by: 8.0 * .pi / 180.0)
            cg.fillEllipse(in: CGRect(x: -3.0, y: -4.8, width: 6.0, height: 9.6))
            cg.restoreGState()

            // Deadpan flat mouth
            cg.setLineWidth(5.2)
            cg.move(to: CGPoint(x: 23.0, y: 52.0))
            cg.addLine(to: CGPoint(x: 41.5, y: 51.2))
            cg.strokePath()

            // Large near eye ring + bold side-glancing pupil
            cg.setLineWidth(5.4)
            cg.strokeEllipse(in: CGRect(x: 52.0 - 11.4, y: 32.8 - 10.5, width: 22.8, height: 21.0))
            cg.fillEllipse(in: CGRect(x: 55.5 - 6.2, y: 33.6 - 6.0, width: 12.4, height: 12.0))

            cg.restoreGState()
            return true
        }
        image.isTemplate = true
        return image
    }

    private enum LaunchError: Error { case noScreen }
}
