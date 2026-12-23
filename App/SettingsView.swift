import AppKit

enum SettingsTab: Int, CaseIterable {
    case general
    case weather
    case calendar
    case companion
    case updates

    var title: String {
        switch self {
        case .general: return tr("通用与外观", "General")
        case .weather: return tr("窗外天气", "Weather")
        case .calendar: return tr("日历与提醒", "Calendar")
        case .updates: return tr("软件更新", "Updates")
        case .companion: return tr("陪伴与作息", "Routine")
        }
    }

    var symbolName: String {
        switch self {
        case .general: return "slider.horizontal.3"
        case .weather: return "cloud.sun"
        case .calendar: return "calendar.badge.clock"
        case .companion: return "moon.stars"
        case .updates: return "arrow.down.circle"
        }
    }
}

/// Top-level Settings page with a fixed macOS-style left sidebar and a strictly mutually exclusive
/// right content container so inactive tabs are always hidden and can never receive click-through or hover events.
final class SettingsView: FlippedView {
    var onLanguageSelected: ((AppLanguage) -> Void)?
    var onThemeSelected: ((AppTheme) -> Void)?
    var onToggleOvertimeFlow: ((Bool) -> Void)?
    var onTogglePin: ((Bool) -> Void)?
    var onToggleHover: ((Bool) -> Void)?
    var onSelectRoomSize: ((RoomSize) -> Void)?
    var onSelectCollapsedStyle: ((NonNotchCollapsedStyle) -> Void)?
    var onChangeDismissShortcut: ((DismissShortcut) -> Void)?
    var onRecordingShortcutChanged: ((Bool) -> Void)?
    var onSelectCalendarAction: (() -> Void)?

    private(set) var activeTab: SettingsTab = .general
    private var theme: AppTheme = .darkNotch

    private let sidebar = SettingsSidebarView()
    private let contentArea = FlippedView()
    private let updates = UpdatePane()
    private let generalPane = GeneralSettingsPane()
    let weatherSettings = WeatherSettingsView(frame: .zero)
    let idleSettings = IdleSettingsView(frame:.zero)
    let agendaSettings = AgendaSettingsView(frame: .zero)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        clipsToBounds = true

        sidebar.onSelectTab = { [weak self] tab in
            self?.selectTab(tab)
        }
        addSubview(sidebar)

        contentArea.wantsLayer = true
        contentArea.clipsToBounds = true
        addSubview(contentArea)

        generalPane.onLanguageSelected = { [weak self] in self?.onLanguageSelected?($0) }
        generalPane.onThemeSelected = { [weak self] theme in self?.onThemeSelected?(theme) }
        generalPane.onToggleOvertimeFlow = { [weak self] value in self?.onToggleOvertimeFlow?(value) }
        generalPane.onTogglePin = { [weak self] value in self?.onTogglePin?(value) }
        generalPane.onToggleHover = { [weak self] value in self?.onToggleHover?(value) }
        generalPane.onSelectRoomSize = { [weak self] size in self?.onSelectRoomSize?(size) }
        generalPane.onSelectCollapsedStyle = { [weak self] style in self?.onSelectCollapsedStyle?(style) }
        generalPane.onChangeDismissShortcut = { [weak self] shortcut in self?.onChangeDismissShortcut?(shortcut) }
        generalPane.onRecordingShortcutChanged = { [weak self] recording in self?.onRecordingShortcutChanged?(recording) }

        agendaSettings.onSelectDefaultCalendar = { [weak self] in self?.onSelectCalendarAction?() }

        for pane in [generalPane, weatherSettings, agendaSettings, idleSettings, updates] as [NSView] {
            pane.wantsLayer = true
            pane.clipsToBounds = true
            contentArea.addSubview(pane)
        }

        applyTabVisibility()
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}

    func configureRoomPreviews(_ art: RoomArtwork) {
        generalPane.configureRoomPreviews(art)
    }

    func selectTab(_ tab: SettingsTab) {
        if activeTab != tab {
            if activeTab == .general { generalPane.cancelShortcutRecording() }
            if activeTab == .companion { window?.makeFirstResponder(nil) }
            if activeTab == .weather { weatherSettings.deactivate() }
            if activeTab == .calendar { agendaSettings.deactivate() }
            activeTab = tab
        }
        applyTabVisibility()
    }

    func resetToDefaultTab() {
        generalPane.cancelShortcutRecording()
        weatherSettings.deactivate()
        agendaSettings.deactivate()
        activeTab = .general
        applyTabVisibility()
    }

    private func applyTabVisibility() {
        sidebar.update(activeTab: activeTab, theme: theme)
        generalPane.isHidden = activeTab != .general
        weatherSettings.isHidden = activeTab != .weather
        agendaSettings.isHidden = activeTab != .calendar
        updates.isHidden = activeTab != .updates
        if !updates.isHidden { updates.refresh() }
        idleSettings.isHidden = activeTab != .companion
        needsLayout = true
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
    }

    func update(theme: AppTheme, allowOvertimeFlow: Bool, pinned: Bool,
                opensOnHover: Bool, roomSize: RoomSize,
                hasPhysicalNotch: Bool = true,
                collapsedStyle: NonNotchCollapsedStyle = .hidden,
                dismissShortcut: DismissShortcut = .default) {
        self.theme = theme
        sidebar.update(activeTab: activeTab, theme: theme)
        updates.appearance = NSAppearance(named: theme.palette.isDark ? .darkAqua : .aqua)
        generalPane.update(theme: theme, allowOvertimeFlow: allowOvertimeFlow, pinned: pinned,
                           opensOnHover: opensOnHover, roomSize: roomSize,
                           hasPhysicalNotch: hasPhysicalNotch, collapsedStyle: collapsedStyle,
                           dismissShortcut: dismissShortcut)
        needsLayout = true
        needsDisplay = true
    }

    private var sidebarWidth: CGFloat {
        bounds.width < 510 ? 102 : 112
    }

    override func layout() {
        super.layout()
        let sw = sidebarWidth
        sidebar.frame = CGRect(x: 0, y: 0, width: sw, height: bounds.height)
        contentArea.frame = CGRect(x: sw, y: 0, width: max(0, bounds.width - sw), height: bounds.height)
        let contentBounds = contentArea.bounds
        generalPane.frame = contentBounds
        weatherSettings.frame = contentBounds
        agendaSettings.frame = contentBounds
        updates.frame = contentBounds
        idleSettings.frame = contentBounds
    }

    override func draw(_ dirtyRect: NSRect) {
        let p = theme.palette
        if p.isDark {
            p.canvasBG.setFill()
            bounds.fill()
        } else {
            PaperAppearance.draw(in: bounds)
        }
    }
}

// MARK: - Left Sidebar

private final class SettingsSidebarView: FlippedView {
    var onSelectTab: ((SettingsTab) -> Void)?

    private var activeTab: SettingsTab = .general
    private var theme: AppTheme = .darkNotch
    private var buttons: [SettingsTabButton] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        clipsToBounds = true
        for tab in SettingsTab.allCases {
            let btn = SettingsTabButton(tab: tab)
            btn.onClick = { [weak self] in self?.onSelectTab?(tab) }
            buttons.append(btn)
            addSubview(btn)
        }
    }

    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}

    func update(activeTab: SettingsTab, theme: AppTheme) {
        self.activeTab = activeTab
        self.theme = theme
        for btn in buttons {
            btn.update(selected: btn.tab == activeTab, theme: theme)
        }
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        let padX: CGFloat = 8
        let topY: CGFloat = 12
        let gap: CGFloat = min(6, max(1, (bounds.height - 184) / 4))
        let btnH: CGFloat = 32
        let btnW = max(1, bounds.width - padX * 2 - 1)
        for (i, btn) in buttons.enumerated() {
            btn.frame = CGRect(x: padX, y: topY + CGFloat(i) * (btnH + gap), width: btnW, height: btnH)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let p = theme.palette
        if p.isDark {
            NSColor.hex(0x131210).setFill()
            bounds.fill()
            p.divider.setFill()
            CGRect(x: bounds.width - 1, y: 0, width: 1, height: bounds.height).fill()
        } else {
            PaperAppearance.draw(in: bounds)
            NSColor.hex(0xF1EBDE, alpha: 0.55).setFill()
            bounds.fill()
            p.border.setFill()
            CGRect(x: bounds.width - 2, y: 0, width: 2, height: bounds.height).fill()
        }
    }
}

private final class SettingsTabButton: NSControl {
    let tab: SettingsTab
    var onClick: (() -> Void)?

    private var selected = false
    private var theme: AppTheme = .darkNotch
    private var hovered = false { didSet { needsDisplay = true } }
    private var pressed = false { didSet { needsDisplay = true } }
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(tab: SettingsTab) {
        self.tab = tab
        super.init(frame: .zero)
        setAccessibilityLabel(tab.title)
    }

    required init?(coder: NSCoder) { nil }

    func update(selected: Bool, theme: AppTheme) {
        self.selected = selected
        self.theme = theme
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard tracking == nil else { return }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false; pressed = false }
    override func mouseDown(with event: NSEvent) { pressed = true }
    override func mouseUp(with event: NSEvent) {
        let wasPressed = pressed
        pressed = false
        guard wasPressed else { return }
        if bounds.contains(convert(event.locationInWindow, from: nil)) {
            onClick?()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let p = theme.palette
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let radius: CGFloat = p.isDark ? 8 : 0

        if selected {
            if p.isDark {
                p.focusAccentSoft.setFill()
                let bg = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
                bg.fill()
                p.focusAccentBorder.setStroke()
                bg.lineWidth = 1
                bg.stroke()
                // Crisp butter-yellow left accent bar
                p.focusAccent.setFill()
                NSBezierPath(roundedRect: CGRect(x: 3.5, y: 7, width: 2.5, height: bounds.height - 14),
                             xRadius: 1.25, yRadius: 1.25).fill()
            } else {
                let box = CGRect(x: 0.5, y: 0.5, width: max(0, bounds.width - 2.5), height: max(0, bounds.height - 2.5))
                p.border.setFill()
                box.offsetBy(dx: 1.5, dy: 1.5).fill()
                p.focusAccent.setFill()
                box.fill()
                p.border.setStroke()
                let stroke = NSBezierPath(rect: box)
                stroke.lineWidth = 1.5
                stroke.stroke()
            }
        } else if hovered || pressed {
            (pressed ? p.cardBG : p.cardHoverBG).setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        }

        let iconColor: NSColor
        let textColor: NSColor
        if selected {
            iconColor = p.isDark ? p.focusAccent : p.focusButtonText
            textColor = p.isDark ? p.primaryText : p.focusButtonText
        } else {
            iconColor = hovered ? p.primaryText : p.secondaryText
            textColor = hovered ? p.primaryText : p.secondaryText
        }

        let iconX: CGFloat = p.isDark ? 9 : 7
        let iconSlotW: CGFloat = 16
        let cfg = NSImage.SymbolConfiguration(pointSize: 11.2, weight: selected ? .semibold : .medium)
            .applying(.init(paletteColors: [iconColor]))
        if let img = NSImage(systemSymbolName: tab.symbolName, accessibilityDescription: tab.title)?
            .withSymbolConfiguration(cfg) {
            let drawW = min(iconSlotW, img.size.width)
            let drawH = img.size.width > 0 ? img.size.height * (drawW / img.size.width) : img.size.height
            let iconRect = CGRect(x: iconX + (iconSlotW - drawW) / 2, y: (bounds.height - drawH) / 2,
                                  width: drawW, height: drawH)
            img.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }

        let fontSize: CGFloat = bounds.width < 90 ? 10.4 : 11.2
        let textX = iconX + iconSlotW + 4
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: selected ? .bold : .medium),
            .foregroundColor: textColor
        ]
        let textSize = (tab.title as NSString).size(withAttributes: attrs)
        let textRect = CGRect(x: textX, y: (bounds.height - textSize.height) / 2 - 0.5,
                              width: max(0, bounds.width - textX - 4), height: textSize.height + 1)
        (tab.title as NSString).draw(in: textRect, withAttributes: attrs)
    }
}

// MARK: - Tab 1: General & Appearance Pane

private final class GeneralSettingsPane: FlippedView {
    var onLanguageSelected: ((AppLanguage) -> Void)?
    var onThemeSelected: ((AppTheme) -> Void)?
    var onToggleOvertimeFlow: ((Bool) -> Void)?
    var onTogglePin: ((Bool) -> Void)?
    var onToggleHover: ((Bool) -> Void)?
    var onSelectRoomSize: ((RoomSize) -> Void)?
    var onSelectCollapsedStyle: ((NonNotchCollapsedStyle) -> Void)?
    var onChangeDismissShortcut: ((DismissShortcut) -> Void)?
    var onRecordingShortcutChanged: ((Bool) -> Void)?

    private var theme: AppTheme = .darkNotch
    private var roomSize: RoomSize = .regular
    private var hasPhysicalNotch = true
    private var collapsedStyle: NonNotchCollapsedStyle = .hidden
    private var dismissShortcut: DismissShortcut = .default
    private var recordingShortcut = false
    private var keyRecordMonitor: Any?

    private let darkCard = ThemeSwatchCard(option: .darkNotch)
    private let roomCard = ThemeSwatchCard(option: .cozyRoom)

    func configureRoomPreviews(_ art: RoomArtwork) {
        darkCard.artwork = art
        roomCard.artwork = art
    }

    private let overtimeSwitch = CompactToggleSwitch()
    private let pinSwitch = CompactToggleSwitch()
    private let hoverSwitch = CompactToggleSwitch()
    private var languageButtons: [AppLanguage: StyledPillButton] = [:]
    private var sizeButtons: [RoomSize: StyledPillButton] = [:]
    private var collapsedStyleButtons: [NonNotchCollapsedStyle: StyledPillButton] = [:]
    private let shortcutButton = StyledPillButton()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        clipsToBounds = true

        darkCard.onClick = { [weak self] in self?.onThemeSelected?(.darkNotch) }
        roomCard.onClick = { [weak self] in self?.onThemeSelected?(.cozyRoom) }
        addSubview(darkCard)
        addSubview(roomCard)

        overtimeSwitch.onToggle = { [weak self] value in self?.onToggleOvertimeFlow?(value) }
        addSubview(overtimeSwitch)

        pinSwitch.onToggle = { [weak self] value in self?.onTogglePin?(value) }
        addSubview(pinSwitch)

        hoverSwitch.onToggle = { [weak self] value in self?.onToggleHover?(value) }
        addSubview(hoverSwitch)

        for language in AppLanguage.allCases {
            let button = StyledPillButton()
            button.titleText = language.title
            button.font = .systemFont(ofSize: 10.5, weight: .semibold)
            button.setAccessibilityLabel(tr("语言", "Language") + ": " + language.title)
            button.onClick = { [weak self] in
                self?.onLanguageSelected?(language)
                self?.updateLanguageButtons()
                self?.needsDisplay = true
            }
            languageButtons[language] = button
            addSubview(button)
        }
        updateLanguageButtons()

        for size in RoomSize.allCases {
            let btn = StyledPillButton()
            btn.titleText = size == .regular ? tr("标准", "Med") : size.title
            btn.onClick = { [weak self] in self?.onSelectRoomSize?(size) }
            sizeButtons[size] = btn
            addSubview(btn)
        }

        for style in NonNotchCollapsedStyle.allCases {
            let btn = StyledPillButton()
            btn.titleText = style.title
            btn.onClick = { [weak self] in self?.onSelectCollapsedStyle?(style) }
            collapsedStyleButtons[style] = btn
            addSubview(btn)
        }

        shortcutButton.font = .systemFont(ofSize: 9.8, weight: .semibold)
        shortcutButton.toolTip = tr("自动展开时按一下立即缩回；若打字易误触可切为仅 Esc 或组合键",
                                    "Press once to collapse auto-expanded popups. Switch to Esc Only or a combo if Space interrupts typing.")
        shortcutButton.onClick = { [weak self] in self?.handleShortcutButtonClick() }
        addSubview(shortcutButton)
    }

    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        if recordingShortcut { cancelShortcutRecording() }
    }

    func cancelShortcutRecording() {
        guard recordingShortcut else { return }
        recordingShortcut = false
        if let monitor = keyRecordMonitor {
            NSEvent.removeMonitor(monitor)
            keyRecordMonitor = nil
        }
        onRecordingShortcutChanged?(false)
        refreshShortcutButton()
    }

    private func beginShortcutRecording() {
        cancelShortcutRecording()
        recordingShortcut = true
        onRecordingShortcutChanged?(true)
        refreshShortcutButton()
        keyRecordMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.recordingShortcut else { return event }
            let code = UInt32(event.keyCode)
            let mods = DismissShortcut.carbonModifiers(from: event.modifierFlags)
            if code == 53 && mods == 0 {
                self.cancelShortcutRecording()
                return nil
            }
            var next = self.dismissShortcut
            next.preset = .custom
            next.customKeyCode = code
            next.customModifiers = mods
            next.customLabel = DismissShortcut.format(keyCode: code, modifiers: mods)
            self.dismissShortcut = next
            self.cancelShortcutRecording()
            self.onChangeDismissShortcut?(next)
            return nil
        }
    }

    private func handleShortcutButtonClick() {
        if recordingShortcut {
            cancelShortcutRecording()
            return
        }
        let menu = NSMenu()
        func addOption(_ title: String, checked: Bool, action: @escaping () -> Void) {
            let item = ClosureMenuItem(title: title, handler: action)
            item.state = checked ? .on : .off
            menu.addItem(item)
        }
        addOption(tr("Esc / 空格（默认）", "Esc / Space (Default)"),
                  checked: dismissShortcut.preset == .escAndSpace) { [weak self] in
            self?.selectShortcutPreset(.escAndSpace)
        }
        addOption(tr("仅 Esc（防打字误触）", "Esc Only (Typing-safe)"),
                  checked: dismissShortcut.preset == .escOnly) { [weak self] in
            self?.selectShortcutPreset(.escOnly)
        }
        addOption(tr("⌥ + 空格", "⌥ + Space"),
                  checked: dismissShortcut.preset == .optionSpace) { [weak self] in
            self?.selectShortcutPreset(.optionSpace)
        }
        menu.addItem(.separator())
        let customTitle = dismissShortcut.preset == .custom
            ? tr("自定义快捷键（当前 \(dismissShortcut.displayTitle)）…", "Custom (\(dismissShortcut.displayTitle))…")
            : tr("自定义快捷键…", "Custom Shortcut…")
        addOption(customTitle, checked: dismissShortcut.preset == .custom) { [weak self] in
            self?.beginShortcutRecording()
        }
        menu.addItem(.separator())
        addOption(tr("关闭", "Off"), checked: dismissShortcut.preset == .disabled) { [weak self] in
            self?.selectShortcutPreset(.disabled)
        }
        menu.popUp(positioning: nil, at: CGPoint(x: 0, y: shortcutButton.bounds.height + 2), in: shortcutButton)
    }

    private func selectShortcutPreset(_ preset: DismissShortcut.Preset) {
        var next = dismissShortcut
        next.preset = preset
        dismissShortcut = next
        refreshShortcutButton()
        onChangeDismissShortcut?(next)
    }

    private func refreshShortcutButton() {
        let p = theme.palette
        if recordingShortcut {
            shortcutButton.titleText = tr("请按键…", "Press key…")
            shortcutButton.bgColor = p.focusAccent
            shortcutButton.textColor = p.focusButtonText
            shortcutButton.borderColor = p.focusAccentBorder
            shortcutButton.hoverBGColor = p.focusAccentDeep
        } else {
            shortcutButton.titleText = dismissShortcut.displayTitle + " ▾"
            shortcutButton.bgColor = p.isDark ? .hex(0x2B2823) : p.inputBG
            shortcutButton.textColor = dismissShortcut.isEnabled ? p.primaryText : p.mutedText
            shortcutButton.borderColor = p.border
            shortcutButton.hoverBGColor = p.cardHoverBG
        }
        shortcutButton.useOutline(p, darkRadius: 5, paperWidth: 1)
    }

    func update(theme: AppTheme, allowOvertimeFlow: Bool, pinned: Bool,
                opensOnHover: Bool, roomSize: RoomSize,
                hasPhysicalNotch: Bool = true,
                collapsedStyle: NonNotchCollapsedStyle = .hidden,
                dismissShortcut: DismissShortcut = .default) {
        self.theme = theme
        self.roomSize = roomSize
        self.hasPhysicalNotch = hasPhysicalNotch
        self.collapsedStyle = collapsedStyle
        self.dismissShortcut = dismissShortcut
        let p = theme.palette

        darkCard.update(selected: theme == .darkNotch, palette: p)
        roomCard.update(selected: theme == .cozyRoom, palette: p)

        func styleSwitch(_ toggle: CompactToggleSwitch, on: Bool, onColor: NSColor, knobOn: NSColor) {
            toggle.isOn = on
            toggle.onColor = onColor
            toggle.offColor = p.isDark ? .hex(0x34312B) : p.inputBG
            toggle.knobOnColor = knobOn
            toggle.knobOffColor = p.isDark ? p.secondaryText : p.primaryText
            toggle.trackBorder = p.isDark ? nil : p.border
        }

        styleSwitch(overtimeSwitch, on: allowOvertimeFlow, onColor: p.focusAccent, knobOn: p.focusButtonText)
        styleSwitch(pinSwitch, on: pinned, onColor: p.todoAccent, knobOn: p.checkMarkColor)
        styleSwitch(hoverSwitch, on: opensOnHover, onColor: p.focusAccent, knobOn: p.focusButtonText)

        for size in RoomSize.allCases {
            guard let btn = sizeButtons[size] else { continue }
            let selected = size == roomSize
            btn.font = .systemFont(ofSize: 9.8, weight: selected ? .bold : .medium)
            btn.bgColor = selected ? p.focusAccent : (p.isDark ? .hex(0x2B2823) : p.inputBG)
            btn.textColor = selected ? p.focusButtonText : p.secondaryText
            btn.borderColor = selected ? p.focusAccentBorder : p.border
            btn.hoverBGColor = selected ? p.focusAccentDeep : p.cardHoverBG
            btn.useOutline(p, darkRadius: 5, paperWidth: 1)
        }

        for style in NonNotchCollapsedStyle.allCases {
            guard let btn = collapsedStyleButtons[style] else { continue }
            btn.isHidden = hasPhysicalNotch
            let selected = style == collapsedStyle
            btn.font = .systemFont(ofSize: 9.4, weight: selected ? .bold : .medium)
            btn.bgColor = selected ? p.focusAccent : (p.isDark ? .hex(0x2B2823) : p.inputBG)
            btn.textColor = selected ? p.focusButtonText : p.secondaryText
            btn.borderColor = selected ? p.focusAccentBorder : p.border
            btn.hoverBGColor = selected ? p.focusAccentDeep : p.cardHoverBG
            btn.useOutline(p, darkRadius: 5, paperWidth: 1)
        }

        refreshShortcutButton()
        needsLayout = true
        needsDisplay = true
    }

    private func updateLanguageButtons() {
        let p = theme.palette
        let selected = AppLanguage.preferred()
        for (language, button) in languageButtons {
            let isSelected = language == selected
            button.bgColor = isSelected ? p.focusAccent : p.cardBG
            button.textColor = isSelected ? p.focusButtonText : p.primaryText
            button.borderColor = p.border
            button.cornerRadius = p.isDark ? 7 : 2
            button.setAccessibilityValue(isSelected ? tr("已选择", "Selected") : "")
        }
    }

    private var rowCount: Int { hasPhysicalNotch ? 5 : 6 }

    private var leftRect: CGRect {
        let padX: CGFloat = 12
        let gap: CGFloat = 12
        let leftW = floor((bounds.width - padX * 2 - gap) * 0.43)
        return CGRect(x: padX, y: 10, width: max(0, leftW), height: max(0, bounds.height - 20))
    }

    private var rightRect: CGRect {
        let l = leftRect
        let padX: CGFloat = 12
        let gap: CGFloat = 12
        return CGRect(x: l.maxX + gap, y: 10, width: max(0, bounds.width - l.maxX - gap - padX), height: max(0, bounds.height - 20))
    }

    private func preferenceRow(_ index: Int) -> CGRect {
        let r = rightRect
        let headerH: CGFloat = 18
        let count = rowCount
        let gap: CGFloat = theme.palette.isDark ? (count >= 6 ? 3 : 4) : 0
        let availH = max(120, r.height - headerH)
        let rowH = floor((availH - gap * CGFloat(count - 1)) / CGFloat(count))
        return CGRect(x: r.minX, y: r.minY + headerH + CGFloat(index) * (rowH + gap), width: r.width, height: rowH)
    }

    override func layout() {
        super.layout()
        let l = leftRect
        let cardGap: CGFloat = 7
        let cardW = floor((l.width - cardGap) / 2)
        let cardH = min(98, max(76, l.height - 56))
        // Keep fixed order (Dark left, Cozy Room right) so cards never jump under cursor when clicked.
        darkCard.frame = CGRect(x: l.minX, y: l.minY + 18, width: cardW, height: cardH)
        roomCard.frame = darkCard.frame.offsetBy(dx: cardW + cardGap, dy: 0)
        updateLanguageButtons()
        for (index, language) in AppLanguage.allCases.enumerated() {
            languageButtons[language]?.frame = CGRect(x: l.minX + CGFloat(index) * (cardW + cardGap),
                                                      y: darkCard.frame.maxY + 22, width: cardW, height: 20)
        }

        let r = rightRect
        overtimeSwitch.frame = CGRect(x: r.maxX - 36, y: preferenceRow(0).midY - 9, width: 28, height: 18)
        pinSwitch.frame = CGRect(x: r.maxX - 36, y: preferenceRow(1).midY - 9, width: 28, height: 18)
        hoverSwitch.frame = CGRect(x: r.maxX - 36, y: preferenceRow(2).midY - 9, width: 28, height: 18)

        let sizeRow = preferenceRow(3)
        let pillGap: CGFloat = 4
        let pillW: CGFloat = min(38, max(30, floor((r.width - 78) / 3)))
        let totalPillsW = pillW * 3 + pillGap * 2
        let startX = r.maxX - totalPillsW - 8
        for (i, size) in RoomSize.allCases.enumerated() {
            sizeButtons[size]?.frame = CGRect(x: startX + CGFloat(i) * (pillW + pillGap),
                                              y: sizeRow.midY - 10, width: pillW, height: 20)
        }

        let shortcutRow = preferenceRow(4)
        let shortcutW: CGFloat = min(104, max(82, floor(r.width * 0.44)))
        shortcutButton.frame = CGRect(x: r.maxX - shortcutW - 8, y: shortcutRow.midY - 10, width: shortcutW, height: 20)

        if !hasPhysicalNotch {
            let styleRow = preferenceRow(5)
            let stylePillW: CGFloat = min(56, max(48, floor((r.width - 82) / 2)))
            let styleTotalW = stylePillW * 2 + 4
            let styleStartX = r.maxX - styleTotalW - 8
            for (i, style) in NonNotchCollapsedStyle.allCases.enumerated() {
                collapsedStyleButtons[style]?.frame = CGRect(x: styleStartX + CGFloat(i) * (stylePillW + 4),
                                                             y: styleRow.midY - 10, width: stylePillW, height: 20)
            }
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

        let l = leftRect
        let r = rightRect

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: p.isDark ? 11 : 12, weight: p.isDark ? .semibold : .bold),
            .foregroundColor: p.isDark ? p.secondaryText : p.primaryText
        ]
        (tr("外观主题", "Appearance") as NSString).draw(at: CGPoint(x: l.minX + 1, y: l.minY), withAttributes: titleAttrs)
        (tr("专注与窗口", "Focus & Window") as NSString).draw(at: CGPoint(x: r.minX + 1, y: r.minY), withAttributes: titleAttrs)

        let languageTitle = AppLanguage.preferred() == .current
            ? tr("语言", "Language")
            : tr("语言 · 重启后生效", "Language · Restart to apply")
        (languageTitle as NSString).draw(at: CGPoint(x: l.minX + 1, y: darkCard.frame.maxY + 6),
                                         withAttributes: titleAttrs)

        let lastIdx = rowCount - 1
        if !p.isDark {
            p.border.setFill()
            let dividerX = (l.maxX + r.minX) / 2
            CGRect(x: dividerX - 1, y: r.minY, width: 2, height: r.height).fill()
            let frame = NSBezierPath(rect: preferenceRow(0).union(preferenceRow(lastIdx)).insetBy(dx: 0.5, dy: 0.5))
            p.cardBG.setFill()
            frame.fill()
            p.border.setStroke()
            frame.lineWidth = 1.8
            frame.stroke()
        }

        var rows: [(String, String)] = [
            (tr("到点心流正计时", "Extend focus time"), tr("不强制打断，手动结束", "Finish manually")),
            (tr("移开鼠标保持展开", "Keep room open"), tr("等同菜单栏固定选项", "Same as the menu bar option")),
            (tr("悬停自动展开", "Open on hover"), tr("光标停在顶边自动打开", "Hover over the top edge")),
            (tr("小屋大小", "Size"), ""),
            (tr("自动展开秒缩键", "Quick dismiss"), "")
        ]
        if !hasPhysicalNotch {
            rows.append((tr("无刘海收起态", "Collapsed"), ""))
        }

        for (idx, row) in rows.enumerated() {
            let box = preferenceRow(idx)
            if p.isDark {
                let path = NSBezierPath(roundedRect: box, xRadius: 7, yRadius: 7)
                p.cardBG.setFill()
                path.fill()
                p.border.setStroke()
                path.lineWidth = 1
                path.stroke()
            } else if idx > 0 {
                p.divider.setFill()
                CGRect(x: box.minX + 2, y: box.minY, width: box.width - 4, height: 1).fill()
            }

            let showSub = !row.1.isEmpty && box.height >= 34
            let fontSize: CGFloat = box.height < 27 ? 10.2 : 10.6
            let mainAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: fontSize, weight: p.isDark ? .medium : .semibold),
                .foregroundColor: p.primaryText
            ]
            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 8.8, weight: .regular),
                .foregroundColor: p.mutedText
            ]
            let titleY = showSub ? (box.minY + 4.0) : (box.midY - (fontSize * 0.65))
            (row.0 as NSString).draw(at: CGPoint(x: box.minX + 8, y: titleY), withAttributes: mainAttrs)
            if showSub {
                (row.1 as NSString).draw(at: CGPoint(x: box.minX + 8, y: box.minY + 18.0), withAttributes: subAttrs)
            }
        }
    }
}

private final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void
    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(trigger), keyEquivalent: "")
        self.target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func trigger() { handler() }
}

private final class ThemeSwatchCard: NSControl {
    var artwork: RoomArtwork?
    private var thumbnail: NSImage?

    // Reuse the live room for the swatch but never start its animation clocks.
    private func roomThumbnail() -> NSImage? {
        if let thumbnail { return thumbnail }
        guard let artwork else { return nil }
        let metrics = NotchMetrics(screenFrame: CGRect(x:0,y:0,width:1440,height:900),
                                   centerX:720,camera:CGSize(width:190,height:32),roomSize:.regular)
        let room = RoomCanvas(metrics:metrics,artwork:artwork)
        room.theme = option
        room.windowPainter.setScene(WindowScene(light:option == .darkNotch ? .night : .day,sky:.clear))
        room.layout()
        let result = NSImage(size:CGSize(width:186,height:180))
        result.lockFocusFlipped(true)
        NSGraphicsContext.current?.cgContext.translateBy(x:-362,y:-46)
        room.draw(room.bounds)
        result.unlockFocus()
        thumbnail = result
        return result
    }

    let option: AppTheme
    var onClick: (() -> Void)?

    private var selected = false
    private var palette = ThemePalette.darkNotch
    private var hovered = false { didSet { needsDisplay = true } }
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(option: AppTheme) {
        self.option = option
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    func update(selected: Bool, palette: ThemePalette) {
        self.selected = selected
        self.palette = palette
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func mouseDown(with event: NSEvent) { onClick?() }

    override func draw(_ dirtyRect: NSRect) {
        let p = palette
        let radius: CGFloat = p.isDark ? 9 : 0
        let cardRect = bounds.insetBy(dx: 1, dy: 1)
        let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: radius, yRadius: radius)
        (selected ? p.focusAccentSoft : (hovered ? p.cardHoverBG : p.cardBG)).setFill()
        cardPath.fill()

        (selected && p.isDark ? p.focusAccent : p.border).setStroke()
        cardPath.lineWidth = selected ? (p.isDark ? 1.5 : 2) : 1
        cardPath.stroke()

        // Mini preview swatch
        let swatchRect = CGRect(x: 6, y: 6, width: max(0, bounds.width - 12), height: max(0, bounds.height - 30))
        let swatchRadius: CGFloat = p.isDark ? 5 : 2
        let swatchPath = NSBezierPath(roundedRect: swatchRect, xRadius: swatchRadius, yRadius: swatchRadius)
        NSGraphicsContext.saveGraphicsState()
        swatchPath.addClip()
        if let thumb = roomThumbnail() {
            let k = max(swatchRect.width/thumb.size.width,swatchRect.height/thumb.size.height)
            let w = k*thumb.size.width, h = k*thumb.size.height
            let target = CGRect(x:swatchRect.midX-w/2,y:swatchRect.midY-h/2,width:w,height:h)
            thumb.draw(in:target,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,
                       hints:[.interpolation:NSImageInterpolation.high])
        } else {
            option.palette.canvasBG.setFill()
            swatchRect.fill()
        }
        NSGraphicsContext.restoreGraphicsState()

        (p.isDark ? NSColor.white.withAlphaComponent(0.1) : p.border).setStroke()
        swatchPath.lineWidth = 1
        swatchPath.stroke()

        let fontSize: CGFloat = bounds.width < 80 ? 9.8 : 10.5
        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: selected ? .semibold : .medium),
            .foregroundColor: selected ? p.primaryText : p.secondaryText
        ]
        (option.title as NSString).draw(at: CGPoint(x: 6, y: bounds.height - 19), withAttributes: labelAttrs)

        if selected {
            let checkAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10.5, weight: .bold),
                .foregroundColor: p.isDark ? p.focusAccent : p.primaryText
            ]
            ("✓" as NSString).draw(at: CGPoint(x: bounds.width - 15, y: bounds.height - 20), withAttributes: checkAttrs)
        }
    }
}

@MainActor protocol UpdateService: AnyObject {
    var automaticChecks: Bool { get set }
    func checkNow()
}

final class UpdatePane: FlippedView {
    static weak var service: UpdateService?
    private let automatic = NSButton(checkboxWithTitle: tr("自动检查更新", "Automatically check for updates"),
                                     target: nil, action: #selector(toggleChecks))

    init() {
        super.init(frame: .zero)
        automatic.target = self
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
        let heading = NSTextField(labelWithString: tr("奶蛙", "Naifrog") + "  v" + version)
        heading.font = .boldSystemFont(ofSize: 17)
        let check = NSButton(title: tr("检查更新…", "Check for Updates…"), target: self, action: #selector(checkNow))
        let history = NSButton(title: tr("历史版本", "Release History"), target: self, action: #selector(openHistory))
        heading.frame = CGRect(x: 20, y: 21, width: 300, height: 26)
        automatic.frame = CGRect(x: 20, y: 60, width: 300, height: 24)
        check.frame = CGRect(x: 14, y: 103, width: 164, height: 34)
        history.frame = CGRect(x: 180, y: 103, width: 146, height: 34)
        for view in [heading, automatic, check, history] as [NSView] { addSubview(view) }
    }

    required init?(coder: NSCoder) { nil }
    func refresh() { automatic.state = Self.service?.automaticChecks == true ? .on : .off }
    @objc private func toggleChecks() { Self.service?.automaticChecks = automatic.state == .on }
    @objc private func checkNow() { Self.service?.checkNow() }
    @objc private func openHistory() {
        NSWorkspace.shared.open(URL(string: "https://github.com/xuyanggao81-gif/naiwa-notch/releases")!)
    }
}

#if WINDOWS_ART
extension SettingsView {
    var exportSidebar: NSView { sidebar }
    var exportGeneral: NSView { generalPane }
    var exportPreferences: [String:NSView] { generalPane.exportPreferences }
}
extension GeneralSettingsPane {
    var exportPreferences: [String:NSView] {
        ["dark":darkCard, "light":roomCard, "flow":overtimeSwitch, "pin":pinSwitch,
         "hover":hoverSwitch, "shortcut":shortcutButton, "zh":languageButtons[.simplifiedChinese]!,
         "en":languageButtons[.english]!, "512":sizeButtons[.compact]!, "560":sizeButtons[.regular]!,
         "640":sizeButtons[.large]!, "hidden":collapsedStyleButtons[.hidden]!, "head":collapsedStyleButtons[.floatingHead]!]
    }
}
#endif
