import AppKit
import Foundation

enum FocusLifecycleEvent {
    case started(duration: TimeInterval)
    case completed(duration: TimeInterval, linkedTodoID: UUID?, linkedTodoTitle: String?)
    case cancelled(elapsed: TimeInterval)
}

@MainActor
final class FocusTimer {
    enum State: Equatable {
        case idle
        case running
        case paused
        case overtimeRunning
        case overtimePaused
        case completed(duration: TimeInterval, linkedTodoID: UUID?, linkedTodoTitle: String?)

        var isActive: Bool {
            switch self {
            case .running, .paused, .overtimeRunning, .overtimePaused: true
            case .idle, .completed: false
            }
        }

        var isRunning: Bool {
            self == .running || self == .overtimeRunning
        }

        var isPaused: Bool {
            self == .paused || self == .overtimePaused
        }

        var isOvertime: Bool {
            self == .overtimeRunning || self == .overtimePaused
        }
    }

    static let presets: [Int] = [15, 30, 45, 60]
    static let minMinutes = 1
    static let maxMinutes = 180

    private let defaults: UserDefaults
    private let uptime: () -> TimeInterval
    private let playSound: (String) -> Void
    private var savedTarget: Int?
    var isShortBreak: Bool { savedTarget != nil }
    private var tickTimer: Timer?
    private var lastUptime: TimeInterval = 0
    private var elapsedSeconds: TimeInterval = 0

    private(set) var state: State = .idle
    private(set) var targetMinutes: Int
    private(set) var todayFocusMinutes: Int = 0
    private(set) var todayCompletedSessions: Int = 0

    var linkedTodoID: UUID? {
        didSet { onChange?() }
    }
    var linkedTodoTitle: String? {
        didSet { onChange?() }
    }

    var allowOvertimeFlow: Bool {
        didSet {
            defaults.set(allowOvertimeFlow, forKey: "focusAllowOvertimeFlow")
            onChange?()
        }
    }

    var onChange: (() -> Void)?
    var onLifecycleEvent: ((FocusLifecycleEvent) -> Void)?

    init(defaults: UserDefaults = .standard,
         uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         playSound: @escaping (String) -> Void = { NSSound(named: $0)?.play() }) {
        self.uptime = uptime
        self.playSound = playSound
        self.defaults = defaults
        let savedMinutes = defaults.integer(forKey: "focusTargetMinutes")
        self.targetMinutes = (Self.minMinutes...Self.maxMinutes).contains(savedMinutes) ? savedMinutes : 30
        self.allowOvertimeFlow = defaults.bool(forKey: "focusAllowOvertimeFlow")
        loadTodayStats()
    }

    var targetDuration: TimeInterval { TimeInterval(targetMinutes * 60) }

    var remainingSeconds: TimeInterval {
        switch state {
        case .idle, .completed:
            return targetDuration
        case .running, .paused:
            return max(0, targetDuration - elapsedSeconds)
        case .overtimeRunning, .overtimePaused:
            return 0
        }
    }

    var overtimeSeconds: TimeInterval {
        max(0, elapsedSeconds - targetDuration)
    }

    var totalElapsedSeconds: TimeInterval {
        elapsedSeconds
    }

    /// Remaining proportion in [0, 1] for progress ring depletion.
    var remainingFraction: CGFloat {
        guard targetDuration > 0 else { return 0 }
        switch state {
        case .idle:
            return min(1, CGFloat(targetMinutes) / 60.0)
        case .running, .paused:
            return CGFloat(max(0, min(1, remainingSeconds / targetDuration)))
        case .overtimeRunning, .overtimePaused, .completed:
            return 1
        }
    }

    /// Text displayed inside the collapsed right-wing circular ring (Scheme A).
    var notchRingText: String {
        switch state {
        case .running, .paused:
            let rem = remainingSeconds
            if rem >= 60 {
                return "\(Int(ceil(rem / 60)))m"
            } else {
                return "\(max(1, Int(ceil(rem))))s"
            }
        case .overtimeRunning, .overtimePaused:
            let mins = Int(overtimeSeconds / 60)
            return "+\(mins)m"
        case .idle, .completed:
            return ""
        }
    }

    var formattedDisplayTime: String {
        switch state {
        case .idle, .completed:
            return String(format: "%02d:00", targetMinutes)
        case .running, .paused:
            let total = Int(ceil(remainingSeconds))
            return String(format: "%02d:%02d", total / 60, total % 60)
        case .overtimeRunning, .overtimePaused:
            let total = Int(floor(overtimeSeconds))
            return String(format: "+%02d:%02d", total / 60, total % 60)
        }
    }

    var estimatedFinishText: String {
        guard state == .running || state == .paused else { return "" }
        let finish = Date().addingTimeInterval(remainingSeconds)
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return tr("预计 \(formatter.string(from: finish)) 完成", "Ends at \(formatter.string(from: finish))")
    }

    func setMinutes(_ minutes: Int) {
        guard !state.isActive else { return }
        let clamped = max(Self.minMinutes, min(Self.maxMinutes, minutes))
        if state != .idle { state = .idle }
        guard clamped != targetMinutes else {
            onChange?()
            return
        }
        targetMinutes = clamped
        defaults.set(clamped, forKey: "focusTargetMinutes")
        onChange?()
    }

    func nudgeMinutes(_ delta: Int) {
        setMinutes(targetMinutes + delta)
    }

    func bindTodo(id: UUID?, title: String?) {
        linkedTodoID = id
        linkedTodoTitle = title
    }

    func start() {
        guard !state.isActive else { return }
        elapsedSeconds = 0
        lastUptime = uptime()
        state = .running
        startTicking()
        if !isShortBreak { onLifecycleEvent?(.started(duration: targetDuration)) }
        onChange?()
    }

    func startShortBreak(minutes: Int = 5) {
        guard !state.isActive else { return }
        linkedTodoID = nil
        linkedTodoTitle = nil
        savedTarget = targetMinutes
        targetMinutes = max(1, min(Self.maxMinutes, minutes))
        start()
    }

    func togglePause() {
        switch state {
        case .running:
            captureElapsed()
            stopTicking()
            state = .paused
            onChange?()
        case .paused:
            lastUptime = uptime()
            state = .running
            startTicking()
            onChange?()
        case .overtimeRunning:
            captureElapsed()
            stopTicking()
            state = .overtimePaused
            onChange?()
        case .overtimePaused:
            lastUptime = uptime()
            state = .overtimeRunning
            startTicking()
            onChange?()
        default:
            break
        }
    }

    func finishOvertimeSession() {
        guard state.isOvertime else { return }
        captureElapsed()
        completeSession(actualDuration: elapsedSeconds)
    }

    func cancel() {
        guard state.isActive else {
            state = .idle
            onChange?()
            return
        }
        captureElapsed()
        let elapsed = elapsedSeconds
        stopTicking()
        elapsedSeconds = 0
        state = .idle
        if let savedTarget {
            targetMinutes = savedTarget
            self.savedTarget = nil
        } else {
            onLifecycleEvent?(.cancelled(elapsed: elapsed))
        }
        onChange?()
    }

    func dismissCompleted() {
        if case .completed = state {
            state = .idle
            onChange?()
        }
    }

    func stop() {
        stopTicking()
    }

    private func startTicking() {
        stopTicking()
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        tickTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func stopTicking() {
        tickTimer?.invalidate()
        tickTimer = nil
    }

    private func captureElapsed() {
        guard state.isRunning else { return }
        let now = uptime()
        let delta = max(0, now - lastUptime)
        elapsedSeconds += delta
        lastUptime = now
    }

    func tick() {
        guard state.isRunning else { return }
        captureElapsed()
        if state == .running && elapsedSeconds >= targetDuration {
            if isShortBreak {
                cancel()
                playSound("Tink")
                return
            }
            if allowOvertimeFlow {
                state = .overtimeRunning
                playSound("Tink")
            } else {
                completeSession(actualDuration: targetDuration)
                return
            }
        }
        onChange?()
    }

    private func completeSession(actualDuration: TimeInterval) {
        stopTicking()
        loadTodayStats()
        let addedMinutes = max(1, Int(round(actualDuration / 60)))
        todayFocusMinutes += addedMinutes
        todayCompletedSessions += 1
        saveTodayStats()
        playSound("Glass")

        let todoID = linkedTodoID
        let todoTitle = linkedTodoTitle
        elapsedSeconds = 0
        state = .completed(duration: actualDuration, linkedTodoID: todoID, linkedTodoTitle: todoTitle)
        onChange?()
        onLifecycleEvent?(.completed(duration: actualDuration, linkedTodoID: todoID, linkedTodoTitle: todoTitle))
    }

    private func todayKey() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    func loadTodayStats() {
        let key = todayKey()
        if defaults.string(forKey: "focusStatsDay") == key {
            todayFocusMinutes = defaults.integer(forKey: "focusStatsMinutes")
            todayCompletedSessions = defaults.integer(forKey: "focusStatsSessions")
        } else {
            todayFocusMinutes = 0
            todayCompletedSessions = 0
            defaults.set(key, forKey: "focusStatsDay")
            defaults.set(0, forKey: "focusStatsMinutes")
            defaults.set(0, forKey: "focusStatsSessions")
        }
    }

    private func saveTodayStats() {
        defaults.set(todayKey(), forKey: "focusStatsDay")
        defaults.set(todayFocusMinutes, forKey: "focusStatsMinutes")
        defaults.set(todayCompletedSessions, forKey: "focusStatsSessions")
    }
}
