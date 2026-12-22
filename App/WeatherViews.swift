import AppKit

final class WeatherSettingsView: FlippedView {
    weak var service: WeatherService?
    let input = NotchTextField()
    private var theme: AppTheme = .darkNotch
    private var display: WeatherDisplay?
    private let search = StyledPillButton()
    private let clear = StyledPillButton()
    private let list = NSScrollView()
    private let document = FlippedView()
    private var rows: [StyledPillButton] = []
    private var modes: [StyledPillButton] = []
    private var status = tr("输入城市名，按回车搜索", "Type a city and press Return")
    private var searching: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        wantsLayer = true
        clipsToBounds = true
        search.titleText = tr("搜索", "Search")
        search.onClick = { [weak self] in self?.searchCities() }
        clear.titleText = tr("清除", "Clear")
        clear.onClick = { [weak self] in
            guard let self else { return }
            self.endEditing()
            self.searching?.cancel()
            self.searching = nil
            self.rows.forEach { $0.removeFromSuperview() }
            self.rows = []
            self.input.stringValue = ""
            self.status = tr("输入城市名，按回车搜索", "Type a city and press Return")
            self.service?.choose(nil)
        }
        input.font = .systemFont(ofSize: 11)
        input.onSubmit = { [weak self] _ in self?.searchCities() }
        list.documentView = document
        list.hasVerticalScroller = true
        list.scrollerStyle = .overlay
        list.autohidesScrollers = true
        list.drawsBackground = false
        for view in [search, clear, input, list] as [NSView] { addSubview(view) }
        for mode in WeatherMode.allCases {
            let button = StyledPillButton()
            button.titleText = mode.title
            button.onClick = { [weak self] in
                self?.endEditing()
                self?.service?.setMode(mode)
            }
            modes.append(button)
            addSubview(button)
        }
    }

    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { endEditing() }

    private func endEditing() {
        guard input.currentEditor() != nil else { return }
        window?.makeFirstResponder(nil)
        input.onEditingChanged?(false)
    }

    func deactivate() {
        endEditing()
        searching?.cancel()
        if searching != nil { status = tr("输入城市名，按回车搜索", "Type a city and press Return") }
        searching = nil
    }

    func close() {
        deactivate()
    }

    func update(theme: AppTheme, display: WeatherDisplay) {
        self.display = display
        self.theme = theme
        let p = theme.palette
        search.style(theme, primary: true)
        clear.style(theme)
        clear.isHidden = display.needsCity
        input.textColor = p.primaryText
        input.placeholderAttributedString = NSAttributedString(string: tr("搜索城市，例如上海", "Search for a city"), attributes: [.foregroundColor: p.mutedText])
        for (mode, button) in zip(WeatherMode.allCases, modes) {
            button.style(theme, primary: mode == service?.mode, size: 10.5)
        }
        rows.forEach { $0.style(theme) }
        needsDisplay = true
    }

    private func searchCities() {
        let query = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        searching?.cancel()
        searching = nil
        rows.forEach { $0.removeFromSuperview() }
        rows = []
        needsDisplay = true
        guard query.count >= 2, let service else {
            status = tr("请输入至少两个字或字母", "Enter at least two characters")
            return
        }
        status = tr("正在搜索城市…", "Searching…")
        searching = Task { [weak self] in
            let results = try? await service.search(query)
            guard let self, !Task.isCancelled else { return }
            self.searching = nil
            self.status = results == nil ? tr("搜索失败，请检查网络后重试", "Search failed. Check your connection.") : tr("没有找到城市，试试拼音或英文", "No cities found. Try another spelling.")
            self.rows = (results ?? []).map { city in
                let button = StyledPillButton()
                let text = city.displayName
                button.titleText = String(text.prefix(19)) + (text.count > 19 ? "…" : "")
                button.toolTip = text
                button.style(self.theme)
                button.onClick = { [weak self] in
                    guard let self else { return }
                    self.endEditing()
                    self.input.stringValue = city.name
                    self.service?.choose(city)
                    self.rows.forEach { $0.removeFromSuperview() }
                    self.rows = []
                    self.status = tr("已选 ", "Selected ") + city.displayName
                    self.needsDisplay = true
                }
                self.document.addSubview(button)
                return button
            }
            self.list.contentView.scroll(to: .zero)
            self.needsLayout = true
            self.needsDisplay = true
        }
    }

    private var split: CGFloat { floor(bounds.width * 0.56) }
    override func layout() {
        super.layout()
        let padX: CGFloat = 12
        let leftMaxX = split - 10
        clear.frame = CGRect(x: leftMaxX - 38, y: 8, width: 38, height: 20)
        search.frame = CGRect(x: leftMaxX - 44, y: 35, width: 44, height: 24)
        input.frame = CGRect(x: padX + 6, y: 39, width: max(40, search.frame.minX - padX - 16), height: 17)
        list.frame = CGRect(x: padX, y: 65, width: max(1, leftMaxX - padX), height: max(1, bounds.height - 87))
        let w = max(1, list.contentSize.width)
        document.frame = CGRect(x: 0, y: 0, width: w, height: max(list.bounds.height, CGFloat(rows.count) * 27))
        for (i, row) in rows.enumerated() {
            row.frame = CGRect(x: 0, y: CGFloat(i) * 27, width: max(1, w - 6), height: 23)
        }
        let rightX = split + 11
        let rightW = max(1, bounds.width - rightX - padX)
        let h = max(22, min(31, floor((bounds.height - 76) / 4)))
        for (i, button) in modes.enumerated() {
            button.frame = CGRect(x: rightX, y: 35 + CGFloat(i) * (h + 6), width: rightW, height: h)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let p = theme.palette
        if p.isDark { p.canvasBG.setFill(); bounds.fill() } else { PaperAppearance.draw(in: bounds) }
        let padX: CGFloat = 12
        let leftMaxX = split - 10
        let rightX = split + 11
        let rightW = max(1, bounds.width - rightX - padX)

        (p.isDark ? p.divider : p.border).setFill()
        CGRect(x: split, y: 10, width: p.isDark ? 1 : 2, height: max(0, bounds.height - 20)).fill()

        let boxRect = CGRect(x: padX, y: 35, width: max(20, search.frame.minX - padX - 6), height: 24)
        let box = NSBezierPath(roundedRect: boxRect, xRadius: p.isDark ? 6 : 0, yRadius: p.isDark ? 6 : 0)
        p.cardBG.setFill()
        box.fill()
        p.border.setStroke()
        box.lineWidth = p.isDark ? 1 : 1.5
        box.stroke()

        let cityHeader = service?.city?.name ?? tr("窗外城市", "City")
        drawPanelLabel(cityHeader, in: CGRect(x: padX + 1, y: 10, width: max(40, leftMaxX - padX - 42), height: 18),
                       color: p.primaryText, size: 11.5, weight: .bold)
        drawPanelLabel(tr("氛围模式", "Window scene"), in: CGRect(x: rightX, y: 10, width: rightW, height: 18),
                       color: p.primaryText, size: 11.5, weight: .bold)

        if rows.isEmpty {
            let textW = max(20, leftMaxX - padX - 4)
            drawPanelLabel(status, in: CGRect(x: padX + 2, y: 72, width: textW, height: 17), color: p.secondaryText, size: 10)
            let info = display?.needsCity == false ? (display?.headline ?? "") : tr("自选城市 · 不申请定位权限", "Choose a city manually")
            drawPanelLabel(info, in: CGRect(x: padX + 2, y: 95, width: textW, height: 17), color: p.primaryText, size: 11, weight: .bold)
            if display?.needsCity == false {
                drawPanelLabel(display?.outlook ?? "", in: CGRect(x: padX + 2, y: 116, width: textW, height: 18), color: p.secondaryText, size: 10)
            }
        }
        drawPanelLabel("Open-Meteo · GeoNames", in: CGRect(x: padX + 1, y: bounds.height - 19, width: max(20, leftMaxX - padX), height: 14),
                       color: p.mutedText, size: 9)
        drawPanelLabel(tr("点小屋窗户查看逐时预报", "Click the window for hourly weather"), in: CGRect(x: rightX, y: bounds.height - 19, width: rightW, height: 14),
                       color: p.mutedText, size: 9.5)
    }
}

final class WeatherCallout: FlippedView {
    var theme: AppTheme = .cozyRoom {
        didSet {
            close.style(theme)
            needsDisplay = true
        }
    }
    var onOpen: (() -> Void)?
    var onClose: (() -> Void)?
    var display: WeatherDisplay? { didSet { needsDisplay = true } }
    private let close = StyledPillButton()

    override init(frame: CGRect) {
        super.init(frame: frame)
        close.iconKind = .close
        close.style(.cozyRoom)
        close.setAccessibilityLabel(tr("关闭天气提示", "Dismiss weather tip"))
        close.onClick = { [weak self] in self?.onClose?() }
        addSubview(close)
    }

    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func mouseDown(with event: NSEvent) { onOpen?() }
    override func layout() {
        super.layout()
        close.frame = CGRect(x: bounds.maxX - 25, y: bounds.midY - 8, width: 16, height: 16)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let display else { return }
        let p = theme.palette
        let box = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 5, yRadius: 5)
        p.cardBG.setFill()
        box.fill()
        p.border.setStroke()
        box.lineWidth = 1.5
        box.stroke()
        let top = display.needsCity ? tr("如果想看窗外天气，", "Want a weather view?") : display.headline
        let bottom = display.needsCity ? tr("去设置中选择城市哦", "Choose a city in Settings") : display.outlook
        drawPanelLabel(top, in: CGRect(x: 9, y: 6, width: bounds.width - 38, height: 16),
                       color: p.primaryText, size: 10.5, weight: .semibold)
        drawPanelLabel(bottom, in: CGRect(x: 9, y: 23, width: bounds.width - 34, height: 16),
                       color: p.secondaryText, size: 9)
    }
}
