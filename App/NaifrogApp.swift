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
        status.button?.title = "奶蛙"
        let menu = NSMenu()
        menu.addItem(item("展开或收起小屋", #selector(toggleRoom)))
        menu.addItem(item("专注时长", #selector(openFocus)))
        menu.addItem(item("To-Do 与日历", #selector(openTodo)))
        menu.addItem(item("事件提醒", #selector(openReminders)))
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

    private enum LaunchError: Error { case noScreen }
}
