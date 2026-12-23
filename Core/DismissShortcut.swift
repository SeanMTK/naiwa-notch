import AppKit
import Carbon.HIToolbox

/// Configurable instant-dismiss shortcut active only while the notch is auto-expanded.
struct DismissShortcut: Codable, Equatable {
    enum Preset: String, Codable, CaseIterable {
        case escAndSpace
        case escOnly
        case optionSpace
        case custom
        case disabled
    }

    struct Binding: Equatable {
        let keyCode: UInt32
        let modifiers: UInt32
    }

    var preset: Preset = .escAndSpace
    var customKeyCode: UInt32 = UInt32(kVK_Escape)
    var customModifiers: UInt32 = 0
    var customLabel: String = ""

    static let `default` = DismissShortcut()
    private static let preferenceKey = "autoExpandDismissShortcut.v1"

    var isEnabled: Bool { !bindings.isEmpty }

    var bindings: [Binding] {
        switch preset {
        case .escAndSpace:
            return [Binding(keyCode: UInt32(kVK_Escape), modifiers: 0),
                    Binding(keyCode: UInt32(kVK_Space), modifiers: 0)]
        case .escOnly:
            return [Binding(keyCode: UInt32(kVK_Escape), modifiers: 0)]
        case .optionSpace:
            return [Binding(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey))]
        case .custom:
            return [Binding(keyCode: customKeyCode, modifiers: customModifiers)]
        case .disabled:
            return []
        }
    }

    var displayTitle: String {
        switch preset {
        case .escAndSpace:
            return tr("Esc / 空格", "Esc / Space")
        case .escOnly:
            return tr("仅 Esc", "Esc Only")
        case .optionSpace:
            return tr("⌥ + 空格", "⌥ + Space")
        case .custom:
            return customLabel.isEmpty ? Self.format(keyCode: customKeyCode, modifiers: customModifiers) : customLabel
        case .disabled:
            return tr("关闭", "Off")
        }
    }

    static func load(from defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: preferenceKey),
              let value = try? JSONDecoder().decode(Self.self, from: data) else {
            return .default
        }
        return value
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.preferenceKey)
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mask: UInt32 = 0
        if flags.contains(.command) { mask |= UInt32(cmdKey) }
        if flags.contains(.option) { mask |= UInt32(optionKey) }
        if flags.contains(.control) { mask |= UInt32(controlKey) }
        if flags.contains(.shift) { mask |= UInt32(shiftKey) }
        return mask
    }

    static func format(keyCode: UInt32, modifiers: UInt32) -> String {
        var parts: [String] = []
        if modifiers & UInt32(controlKey) != 0 { parts.append("⌃") }
        if modifiers & UInt32(optionKey) != 0 { parts.append("⌥") }
        if modifiers & UInt32(shiftKey) != 0 { parts.append("⇧") }
        if modifiers & UInt32(cmdKey) != 0 { parts.append("⌘") }
        parts.append(keyName(for: keyCode))
        return parts.joined(separator: parts.count > 1 ? "" : "")
    }

    static func keyName(for keyCode: UInt32) -> String {
        switch Int(keyCode) {
        case kVK_Escape: return "Esc"
        case kVK_Space: return tr("空格", "Space")
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Delete: return "⌫"
        case kVK_ForwardDelete: return "⌦"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_ANSI_Grave: return "`"
        case kVK_ANSI_Minus: return "-"
        case kVK_ANSI_Equal: return "="
        case kVK_ANSI_LeftBracket: return "["
        case kVK_ANSI_RightBracket: return "]"
        case kVK_ANSI_Semicolon: return ";"
        case kVK_ANSI_Quote: return "'"
        case kVK_ANSI_Comma: return ","
        case kVK_ANSI_Period: return "."
        case kVK_ANSI_Slash: return "/"
        case kVK_ANSI_Backslash: return "\\"
        default: return "Key\(keyCode)"
        }
    }
}

/// Zero-permission dynamic global hotkey monitor using Carbon RegisterEventHotKey.
/// Registers bindings ONLY while the room is auto-expanded and unregisters immediately on collapse.
@MainActor
final class AutoDismissHotKeyMonitor {
    private static let signature: OSType = 0x4E464453 // 'NFDS'
    private var hotKeys: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private var fallbackTimer: Timer?
    private var fallbackBindings: [DismissShortcut.Binding] = []
    private var activeSignature: [DismissShortcut.Binding] = []
    private var onTrigger: (() -> Void)?

    var isActive: Bool { !hotKeys.isEmpty || fallbackTimer != nil }

    func activate(shortcut: DismissShortcut, onTrigger: @escaping () -> Void) {
        let bindings = shortcut.bindings
        guard !bindings.isEmpty else {
            deactivate()
            return
        }
        if isActive && activeSignature == bindings {
            self.onTrigger = onTrigger
            return
        }
        deactivate()
        self.onTrigger = onTrigger
        self.activeSignature = bindings

        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        let target = GetApplicationEventTarget()
        let installed = InstallEventHandler(target, { _, event, context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                    EventParamType(typeEventHotKeyID), nil,
                                    MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                  key.signature == AutoDismissHotKeyMonitor.signature else {
                return OSStatus(eventNotHandledErr)
            }
            let monitor = Unmanaged<AutoDismissHotKeyMonitor>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { [weak monitor] in monitor?.fire() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)

        var uncaptured: [DismissShortcut.Binding] = []
        if installed == noErr {
            for (idx, binding) in bindings.enumerated() {
                var ref: EventHotKeyRef?
                let id = EventHotKeyID(signature: Self.signature, id: UInt32(idx + 1))
                if RegisterEventHotKey(binding.keyCode, binding.modifiers, id, target, 0, &ref) == noErr,
                   let ref {
                    hotKeys.append(ref)
                } else {
                    uncaptured.append(binding)
                }
            }
        } else {
            uncaptured = bindings
        }

        if !uncaptured.isEmpty {
            fallbackBindings = uncaptured
            let timer = Timer(timeInterval: 0.03, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.pollFallback() }
            }
            RunLoop.main.add(timer, forMode: .common)
            fallbackTimer = timer
        }
    }

    func deactivate() {
        for ref in hotKeys { UnregisterEventHotKey(ref) }
        hotKeys.removeAll()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
        fallbackTimer?.invalidate()
        fallbackTimer = nil
        fallbackBindings.removeAll()
        activeSignature.removeAll()
        onTrigger = nil
    }

    private func pollFallback() {
        let flags = Self.currentCarbonModifiers()
        for binding in fallbackBindings {
            guard CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(binding.keyCode)) else { continue }
            if binding.modifiers == 0 ? (flags == 0) : (flags == binding.modifiers) {
                fire()
                return
            }
        }
    }

    private static func currentCarbonModifiers() -> UInt32 {
        DismissShortcut.carbonModifiers(from: NSEvent.modifierFlags)
    }

    private func fire() {
        let action = onTrigger
        deactivate()
        action?()
    }

    deinit {
        for ref in hotKeys { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
        fallbackTimer?.invalidate()
    }
}
