import AppKit
import Foundation

enum ReminderKind: String, CaseIterable, Codable {
    case water
    case exercise

    var title: String {
        switch self {
        case .water: tr("喝水提醒", "Water")
        case .exercise: tr("运动提醒", "Exercise")
        }
    }

    var shortActionNote: String {
        switch self {
        case .water: tr("到点展开小屋 · 奶蛙去喝水", "Naifrog opens the room and takes a sip")
        case .exercise: tr("到点展开小屋 · 奶蛙举哑铃做飞鸟", "Naifrog opens the room and does lateral raises")
        }
    }

    var defaultIntervalMinutes: Int {
        switch self {
        case .water: 45
        case .exercise: 60
        }
    }

    var accentColor: NSColor {
        switch self {
        case .water: .hex(0x5DA9D6)
        case .exercise: .hex(0xE08B58)
        }
    }
}

struct ReminderConfig: Codable, Equatable {
    let kind: ReminderKind
    var isEnabled: Bool
    var intervalMinutes: Int
}

@MainActor
final class ReminderManager {
    static let presets: [Int] = [30, 45, 60, 90]
    static let minMinutes = 1
    static let maxMinutes = 240

    private let defaults: UserDefaults
    private var configs: [ReminderKind: ReminderConfig] = [:]
    private var nextFireUptime: [ReminderKind: TimeInterval] = [:]
    private var tickTimer: Timer?

    private(set) var sleeping = false

    func setSleeping(_ value: Bool) {
        guard value != sleeping else { return }
        sleeping = value
        nextFireUptime.removeAll()
        if !sleeping { scheduleAllEnabled() }
        syncTickTimer()
        onChange?()
    }

    var onChange: (() -> Void)?
    var onReminderTriggered: ((ReminderKind) -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        loadConfigs()
        scheduleAllEnabled()
        syncTickTimer()
    }

    func config(for kind: ReminderKind) -> ReminderConfig {
        configs[kind] ?? ReminderConfig(kind: kind, isEnabled: false, intervalMinutes: kind.defaultIntervalMinutes)
    }

    var hasAnyEnabled: Bool {
        ReminderKind.allCases.contains { config(for: $0).isEnabled }
    }

    func remainingSeconds(for kind: ReminderKind) -> TimeInterval? {
        guard !sleeping, config(for: kind).isEnabled, let target = nextFireUptime[kind] else { return nil }
        return max(0, target - ProcessInfo.processInfo.systemUptime)
    }

    func formattedRemaining(for kind: ReminderKind) -> String? {
        guard let rem = remainingSeconds(for: kind) else { return nil }
        let total = Int(ceil(rem))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    func nextFireClockText(for kind: ReminderKind) -> String? {
        if sleeping { return tr("奶蛙睡觉中 · 起床后重新计时", "Asleep · Timer restarts on waking") }
        guard let rem = remainingSeconds(for: kind) else { return nil }
        let fireDate = Date().addingTimeInterval(rem)
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        return tr("下次提醒 \(fmt.string(from: fireDate))", "Next alert at \(fmt.string(from: fireDate))")
    }

    func setEnabled(_ enabled: Bool, for kind: ReminderKind) {
        var cfg = config(for: kind)
        guard cfg.isEnabled != enabled else { return }
        cfg.isEnabled = enabled
        configs[kind] = cfg
        if enabled {
            nextFireUptime[kind] = ProcessInfo.processInfo.systemUptime + TimeInterval(cfg.intervalMinutes * 60)
        } else {
            nextFireUptime.removeValue(forKey: kind)
        }
        saveConfigs()
        syncTickTimer()
        onChange?()
    }

    func setInterval(_ minutes: Int, for kind: ReminderKind) {
        let clamped = max(Self.minMinutes, min(Self.maxMinutes, minutes))
        var cfg = config(for: kind)
        guard cfg.intervalMinutes != clamped else { return }
        cfg.intervalMinutes = clamped
        configs[kind] = cfg
        if cfg.isEnabled {
            nextFireUptime[kind] = ProcessInfo.processInfo.systemUptime + TimeInterval(clamped * 60)
        }
        saveConfigs()
        onChange?()
    }

    func nudgeInterval(_ delta: Int, for kind: ReminderKind) {
        setInterval(config(for: kind).intervalMinutes + delta, for: kind)
    }

    func deferTrigger(for kind: ReminderKind, by seconds: TimeInterval) {
        guard config(for: kind).isEnabled else { return }
        nextFireUptime[kind] = ProcessInfo.processInfo.systemUptime + seconds
        onChange?()
    }

    func resetCountdown(for kind: ReminderKind) {
        let cfg = config(for: kind)
        guard cfg.isEnabled else { return }
        nextFireUptime[kind] = ProcessInfo.processInfo.systemUptime + TimeInterval(cfg.intervalMinutes * 60)
        onChange?()
    }

    func stop() {
        tickTimer?.invalidate()
        tickTimer = nil
    }

    private func scheduleAllEnabled() {
        let now = ProcessInfo.processInfo.systemUptime
        for kind in ReminderKind.allCases {
            let cfg = config(for: kind)
            if cfg.isEnabled {
                nextFireUptime[kind] = now + TimeInterval(cfg.intervalMinutes * 60)
            }
        }
    }

    private func syncTickTimer() {
        if hasAnyEnabled && !sleeping {
            if tickTimer == nil {
                let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.tick() }
                }
                tickTimer = timer
                RunLoop.main.add(timer, forMode: .common)
            }
        } else {
            tickTimer?.invalidate()
            tickTimer = nil
        }
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        var triggeredKinds: [ReminderKind] = []
        for kind in ReminderKind.allCases {
            let cfg = config(for: kind)
            guard cfg.isEnabled, let target = nextFireUptime[kind] else { continue }
            if now >= target {
                nextFireUptime[kind] = now + TimeInterval(cfg.intervalMinutes * 60)
                triggeredKinds.append(kind)
            }
        }
        onChange?()
        for kind in triggeredKinds {
            onReminderTriggered?(kind)
        }
    }

    private func loadConfigs() {
        if let data = defaults.data(forKey: "reminderConfigs"),
           let decoded = try? JSONDecoder().decode([ReminderConfig].self, from: data) {
            for cfg in decoded {
                configs[cfg.kind] = ReminderConfig(
                    kind: cfg.kind,
                    isEnabled: cfg.isEnabled,
                    intervalMinutes: max(Self.minMinutes, min(Self.maxMinutes, cfg.intervalMinutes))
                )
            }
        }
        for kind in ReminderKind.allCases where configs[kind] == nil {
            configs[kind] = ReminderConfig(kind: kind, isEnabled: false, intervalMinutes: kind.defaultIntervalMinutes)
        }
    }

    private func saveConfigs() {
        let list = ReminderKind.allCases.map { config(for: $0) }
        if let data = try? JSONEncoder().encode(list) {
            defaults.set(data, forKey: "reminderConfigs")
        }
    }
}
