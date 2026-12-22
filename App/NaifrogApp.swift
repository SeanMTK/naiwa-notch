import AppKit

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
private final class AppDelegate: NSObject, NSApplicationDelegate {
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
            controller = notch
            installMenu()
            notch.start()
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = "奶蛙小屋无法启动"
            alert.informativeText = "请确认显示器已连接，且应用资源完整。\n\(error)"
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
            NSApp.terminate(nil)
        }
    }

    func applicationWillTerminate(_ notification: Notification) { controller?.stop() }

    private func installMenu() {
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = status.button {
            button.title = ""
            button.image = Self.makeStatusBarIcon()
            button.imagePosition = .imageOnly
            button.toolTip = "奶蛙"
            button.setAccessibilityLabel("奶蛙")
        }
        let menu = NSMenu()
        menu.addItem(item("展开或收起小屋", #selector(toggleRoom)))
        menu.addItem(item("专注时长", #selector(openFocus)))
        menu.addItem(item("To-Do 与日历", #selector(openTodo)))
        menu.addItem(item("事件提醒", #selector(openReminders)))
        menu.addItem(item("试播专注庆祝", #selector(previewCelebration)))
        menu.addItem(item("音乐控制", #selector(openMusic)))
        menu.addItem(.separator())

        let hover = item("悬停自动展开", #selector(toggleHover))
        hoverItem = hover
        menu.addItem(hover)
        let pin = item("移开鼠标时保持展开", #selector(togglePin))
        pinItem = pin
        menu.addItem(pin)

        let themesMenu = NSMenu()
        for theme in AppTheme.allCases {
            let option = item(theme.title, #selector(chooseTheme(_:)))
            option.representedObject = theme.rawValue
            themeItems[theme] = option
            themesMenu.addItem(option)
        }
        let themeRoot = NSMenuItem(title: "界面主题", action: nil, keyEquivalent: "")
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
        let size = NSMenuItem(title: "小屋大小", action: nil, keyEquivalent: "")
        size.submenu = roomSizes
        menu.addItem(size)
        menu.addItem(.separator())
        menu.addItem(item("退出奶蛙", #selector(quit)))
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
