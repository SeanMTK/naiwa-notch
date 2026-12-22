import AppKit

enum NotchPage: Equatable {
    case room
    case focus
    case todo
    case reminders
    case music
    case settings
}

enum AppTheme: String, CaseIterable {
    case darkNotch
    case cozyRoom

    static let storageKey = "appTheme"

    var title: String {
        switch self {
        case .darkNotch: tr("深色刘海", "Dark Milano")
        case .cozyRoom: tr("小屋同色", "Light Wood")
        }
    }

    var palette: ThemePalette {
        switch self {
        case .darkNotch: ThemePalette.darkNotch
        case .cozyRoom: ThemePalette.cozyRoom
        }
    }

    static func load(from defaults: UserDefaults = .standard) -> AppTheme {
        if let raw = defaults.string(forKey: storageKey), let theme = AppTheme(rawValue: raw) {
            return theme
        }
        return .cozyRoom
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.storageKey)
    }
}

struct ThemePalette {
    let isDark: Bool
    let topBarBG: NSColor
    let topBarDivider: NSColor
    let canvasBG: NSColor
    let cardBG: NSColor
    let cardHoverBG: NSColor
    let inputBG: NSColor
    let border: NSColor
    let divider: NSColor

    let primaryText: NSColor
    let secondaryText: NSColor
    let mutedText: NSColor

    let focusAccent: NSColor
    let focusAccentDeep: NSColor
    let focusAccentSoft: NSColor
    let focusAccentBorder: NSColor
    let focusButtonText: NSColor
    let dialTrack: NSColor
    let dialTick: NSColor

    let todoAccent: NSColor
    let todoAccentSoft: NSColor
    let todoAccentBorder: NSColor
    let checkMarkColor: NSColor

    let topBarButtonBG: NSColor
    let topBarButtonBorder: NSColor
    let topBarButtonText: NSColor
    let topBarActiveFocusBG: NSColor
    let topBarActiveFocusBorder: NSColor
    let topBarActiveFocusText: NSColor
    let topBarActiveTodoBG: NSColor
    let topBarActiveTodoBorder: NSColor
    let topBarActiveTodoText: NSColor

    let dangerText: NSColor

    static let darkNotch = ThemePalette(
        isDark: true,
        topBarBG: .hex(0x161513),
        topBarDivider: .clear,
        canvasBG: .hex(0x161513),
        cardBG: .hex(0x201F1C),
        cardHoverBG: .hex(0x272521),
        inputBG: .hex(0x1D1C19),
        border: .hex(0x322F29),
        divider: .hex(0x2F2C26),
        primaryText: .hex(0xF5F2EB),
        secondaryText: .hex(0x9A9386),
        mutedText: .hex(0x6E685D),
        focusAccent: .hex(0xF4C858),
        focusAccentDeep: .hex(0xE3B43E),
        focusAccentSoft: .hex(0xF4C858, alpha: 0.14),
        focusAccentBorder: .hex(0xF4C858, alpha: 0.48),
        focusButtonText: .hex(0x241B0B),
        dialTrack: .hex(0x2A2722),
        dialTick: .hex(0x37332C),
        todoAccent: .hex(0x88B8A8),
        todoAccentSoft: .hex(0x88B8A8, alpha: 0.16),
        todoAccentBorder: .hex(0x9BD0BE, alpha: 0.38),
        checkMarkColor: .hex(0x161513),
        topBarButtonBG: NSColor.white.withAlphaComponent(0.06),
        topBarButtonBorder: NSColor.white.withAlphaComponent(0.09),
        topBarButtonText: .hex(0xF5F0E6, alpha: 0.66),
        topBarActiveFocusBG: .hex(0xF4C858, alpha: 0.16),
        topBarActiveFocusBorder: .hex(0xF4C858, alpha: 0.44),
        topBarActiveFocusText: .hex(0xF6CE66),
        topBarActiveTodoBG: .hex(0x88B8A8, alpha: 0.18),
        topBarActiveTodoBorder: .hex(0x9BD0BE, alpha: 0.42),
        topBarActiveTodoText: .hex(0xA1D5C3),
        dangerText: .hex(0xE88473)
    )

    static let cozyRoom = ThemePalette(
        isDark: false,
        topBarBG: PaperAppearance.background,
        topBarDivider: .hex(0xD9D1C3),
        canvasBG: PaperAppearance.background,
        cardBG: PaperAppearance.surface,
        cardHoverBG: .hex(0xF0EBDF),
        inputBG: PaperAppearance.surface,
        border: PaperAppearance.ink,
        divider: .hex(0xD9D1C3),
        primaryText: PaperAppearance.ink,
        secondaryText: .hex(0x514A3E),
        mutedText: .hex(0x6E675B),
        focusAccent: PaperAppearance.yellow,
        focusAccentDeep: .hex(0xEDC349),
        focusAccentSoft: .hex(0xFFF4C8),
        focusAccentBorder: PaperAppearance.ink,
        focusButtonText: PaperAppearance.ink,
        dialTrack: PaperAppearance.alternateFloor,
        dialTick: .hex(0xD9D1C3),
        todoAccent: PaperAppearance.yellow,
        todoAccentSoft: PaperAppearance.alternateFloor,
        todoAccentBorder: PaperAppearance.ink,
        checkMarkColor: PaperAppearance.ink,
        topBarButtonBG: PaperAppearance.surface,
        topBarButtonBorder: PaperAppearance.ink,
        topBarButtonText: PaperAppearance.ink,
        topBarActiveFocusBG: PaperAppearance.yellow,
        topBarActiveFocusBorder: PaperAppearance.ink,
        topBarActiveFocusText: PaperAppearance.ink,
        topBarActiveTodoBG: PaperAppearance.yellow,
        topBarActiveTodoBorder: PaperAppearance.ink,
        topBarActiveTodoText: PaperAppearance.ink,
        dangerText: .hex(0xA7342B)
    )
}

enum PaperAppearance {
    static let background = NSColor.hex(0xFCFBF7)
    static let surface = NSColor.hex(0xFFFEFA)
    static let ink = NSColor.hex(0x211F1A)
    static let yellow = NSColor.hex(0xF6D45F)
    static let floor = NSColor.hex(0xDED3C2)
    static let alternateFloor = NSColor.hex(0xE8DFD1)

    static func draw(in rect: CGRect) {
        guard !rect.isEmpty else { return }
        background.setFill()
        rect.fill()

        let grid = NSBezierPath()
        for x in stride(from: rect.minX + 5, to: rect.maxX, by: 11) {
            grid.move(to: CGPoint(x: x, y: rect.minY))
            grid.line(to: CGPoint(x: x, y: rect.maxY))
        }
        for y in stride(from: rect.minY + 4, to: rect.maxY, by: 11) {
            grid.move(to: CGPoint(x: rect.minX, y: y))
            grid.line(to: CGPoint(x: rect.maxX, y: y))
        }
        NSColor.hex(0x36322E, alpha: 0.07).setStroke()
        grid.lineWidth = 0.5
        grid.stroke()
    }
}

extension NSColor {
    static func hex(_ value: Int, alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
                green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255,
                alpha: alpha)
    }
}
