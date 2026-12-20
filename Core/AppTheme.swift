import AppKit

enum NotchPage: Equatable {
    case room
    case focus
    case todo
    case reminders
    case settings
}

enum AppTheme: String, CaseIterable {
    case darkNotch
    case cozyRoom

    static let storageKey = "appTheme"

    var title: String {
        switch self {
        case .darkNotch: "深色刘海"
        case .cozyRoom: "小屋同色"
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
        return .darkNotch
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
        topBarBG: .hex(0x84A99D),
        topBarDivider: .hex(0x634836, alpha: 0.15),
        canvasBG: .hex(0xF7F2E7),
        cardBG: .hex(0xEFE9DC),
        cardHoverBG: .hex(0xE8E0D0),
        inputBG: .hex(0xFFFDF8),
        border: .hex(0xDFD5C3),
        divider: .hex(0xDDD3C1),
        primaryText: .hex(0x3E3026),
        secondaryText: .hex(0x7A6959),
        mutedText: .hex(0x9D8D7D),
        focusAccent: .hex(0xE5B33B),
        focusAccentDeep: .hex(0xD39F28),
        focusAccentSoft: .hex(0xFCF3D9),
        focusAccentBorder: .hex(0xE0B13B),
        focusButtonText: .hex(0x36250B),
        dialTrack: .hex(0xE5DCCB),
        dialTick: .hex(0xD9CEBA),
        todoAccent: .hex(0x6B9A8A),
        todoAccentSoft: .hex(0xDFECE7),
        todoAccentBorder: .hex(0x79A696),
        checkMarkColor: .hex(0xFFFDF8),
        topBarButtonBG: .hex(0xF7F2E7, alpha: 0.24),
        topBarButtonBorder: .hex(0xFFFCF4, alpha: 0.32),
        topBarButtonText: .hex(0xFFFDF8),
        topBarActiveFocusBG: .hex(0xFFF9E8),
        topBarActiveFocusBorder: .hex(0xE0B13B),
        topBarActiveFocusText: .hex(0x9A6E10),
        topBarActiveTodoBG: .hex(0xFAF6EC),
        topBarActiveTodoBorder: .hex(0x5C8678),
        topBarActiveTodoText: .hex(0x376152),
        dangerText: .hex(0xC25646)
    )
}

extension NSColor {
    static func hex(_ value: Int, alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
                green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255,
                alpha: alpha)
    }
}
