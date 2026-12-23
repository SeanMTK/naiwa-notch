import AppKit
import IOKit.pwr_mgt
import UserNotifications

struct IdlePreferences: Codable, Equatable {
    var enabled = false
    var minutes = 5
    var resetOnKeyboard = true
    var sleepProtection = true
    var automaticSleep = false
    var sleepStart = 22 * 60
    var sleepEnd = 8 * 60
    var muteKnocks = false

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try values.decode(Bool.self, forKey: .enabled)
        minutes = try values.decode(Int.self, forKey: .minutes)
        resetOnKeyboard = try values.decode(Bool.self, forKey: .resetOnKeyboard)
        automaticSleep = try values.decodeIfPresent(Bool.self, forKey: .automaticSleep) ?? false
        sleepProtection = try values.decode(Bool.self, forKey: .sleepProtection)
        sleepStart = try values.decode(Int.self, forKey: .sleepStart)
        sleepEnd = try values.decode(Int.self, forKey: .sleepEnd)
        muteKnocks = try values.decodeIfPresent(Bool.self, forKey: .muteKnocks) ?? false
    }

    private static let key = "idle.preferences.v1"

    func quiet(at minute: Int) -> Bool {
        guard sleepProtection else { return false }
        if sleepStart < sleepEnd { return minute >= sleepStart && minute < sleepEnd }
        return minute >= sleepStart || minute < sleepEnd
    }

    static func load(from defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey:key),
              let value = try? JSONDecoder().decode(Self.self, from:data),
              (1...1440).contains(value.minutes), (0..<1440).contains(value.sleepStart),
              (0..<1440).contains(value.sleepEnd), value.sleepStart != value.sleepEnd else { return Self() }
        return value
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(self), forKey:Self.key)
    }
}

// Separate the eligibility decision from all hardware, notification and window effects.
struct IdleGate {
    enum Action: Equatable { case none, wake, notify(wake: Bool), show }
    private enum State { case monitoring, waking, awaitingUnlock, showing }
    private var state = State.monitoring
    private var since: TimeInterval = 0
    var waiting: Bool { state == .waking || state == .awaitingUnlock }

    mutating func reset(at time: TimeInterval) {
        state = .monitoring
        since = time
    }

    mutating func evaluate(_ prefs: IdlePreferences, now: TimeInterval, mouse: TimeInterval,
                           keys: TimeInterval, quiet: Bool, fullScreen: Bool, busy: Bool,
                           locked: Bool, displayAsleep: Bool) -> Action {
        guard prefs.enabled, !quiet, !fullScreen else { reset(at:now); return .none }
        if state == .showing { return .none }
        if state == .monitoring {
            let elapsed = min(now - since, mouse, prefs.resetOnKeyboard ? keys : .infinity)
            guard elapsed >= Double(prefs.minutes * 60), !busy else { return .none }
            if locked {
                state = .awaitingUnlock
                return .notify(wake:displayAsleep)
            }
            if displayAsleep {
                state = .waking
                return .wake
            }
        }
        if locked {
            if state == .waking {
                state = .awaitingUnlock
                return .notify(wake:false)
            }
            return .none
        }
        guard !displayAsleep, !busy else { return .none }
        state = .showing
        return .show
    }
}

@MainActor
final class IdleMonitor: NSObject {
    private(set) var preferences: IdlePreferences
    var busy: () -> Bool = { false }
    var present: () -> Void = {}
    var hide: () -> Void = {}
    private let defaults: UserDefaults
    private var gate = IdleGate()
    private var timer: Timer?
    private var screenLocked = false
    private var sleeping = false
    private var onConsole = true
    private var displayOff = false
    private var showing = false
    private(set) var previewing = false
    private var protectedScreen = false
    private var notified = false
    private static let noticeID = "naifrog.idle.return"
    private var uptime: Double { ProcessInfo.processInfo.systemUptime }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        preferences = .load(from:defaults)
        super.init()
    }

    func start() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self, selector:#selector(systemChanged), name:name, object:nil)
        }
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            DistributedNotificationCenter.default().addObserver(self, selector:#selector(systemChanged),
                name:Notification.Name(name), object:nil, suspensionBehavior:.deliverImmediately)
        }
        screenLocked = sessionLocked
        schedule()
    }

    func stop() {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        DistributedNotificationCenter.default().removeObserver(self)
        timer?.invalidate()
        dismiss()
    }

    func configure(_ value: IdlePreferences) {
        let enabling = !preferences.enabled && value.enabled
        preferences = value
        preferences.save(to:defaults)
        if enabling && Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound]) { _,_ in }
        }
        schedule()
    }

    private(set) var away = false

    func setAway(_ value: Bool) {
        guard away != value else { return }
        away = value
        schedule()
    }

    private func schedule() {
        timer?.invalidate()
        dismiss()
        guard !away, preferences.enabled else { return }
        let timer = Timer(timeInterval:1, repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        timer.tolerance = 0.2
        self.timer = timer
        RunLoop.main.add(timer, forMode:.common)
    }

    func preview() -> Bool {
        guard !away, !showing, !sleeping, !screenLocked, onConsole, !displayOff, !busy() else { return false }
        previewing = true
        showing = true
        present()
        return true
    }

    func dismiss() {
        previewing = false
        gate.reset(at:uptime)
        if showing { showing = false; hide() }
        if notified {
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers:[Self.noticeID])
            notified = false
        }
    }

    private var sessionLocked: Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String:Any]
        return session?["CGSSessionScreenIsLocked"] as? Bool == true
    }

    @objc private func systemChanged(_ note: Notification) {
        switch note.name {
        case NSWorkspace.willSleepNotification: sleeping = true
        case NSWorkspace.didWakeNotification: sleeping = false
        case NSWorkspace.screensDidSleepNotification: displayOff = true
        case NSWorkspace.screensDidWakeNotification: displayOff = false
        case NSWorkspace.sessionDidResignActiveNotification: onConsole = false
        case NSWorkspace.sessionDidBecomeActiveNotification: onConsole = true
        case Notification.Name("com.apple.screenIsLocked"): screenLocked = true
        case Notification.Name("com.apple.screenIsUnlocked"): screenLocked = false
        default: return
        }
        if showing && (screenLocked || sleeping || displayOff || !onConsole) { dismiss() }
        sample()
    }

    private static func idle(_ types: [CGEventType]) -> Double {
        types.map { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType:$0) }.min() ?? 0
    }

    private func sample() {
        guard !away, !sleeping, preferences.enabled else { return }
        let locked = screenLocked || sessionLocked
        if previewing {
            if locked || displayOff { dismiss() }
            return
        }
        guard onConsole || locked else { return }
        let mouse = Self.idle([.mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown,
                               .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .scrollWheel])
        let keys = preferences.resetOnKeyboard ? Self.idle([.keyDown,.flagsChanged]) : .infinity
        let calendar = Calendar.current
        let date = Date()
        let minute = calendar.component(.hour, from:date) * 60 + calendar.component(.minute, from:date)
        let quiet = preferences.quiet(at:minute)
        let dark = displayOff || CGDisplayIsAsleep(CGMainDisplayID()) != 0
        // Only enumerate window geometry near the threshold. Don't inspect titles or capture screen pixels.
        if !locked && !dark {
            let nearThreshold = min(mouse, keys) >= Double(preferences.minutes * 60) - 2
            protectedScreen = (showing || gate.waiting || nearThreshold) && Self.fullScreen()
        }
        if quiet || protectedScreen {
            dismiss()
            return
        }
        if showing {
            if locked || dark { dismiss() }
            return
        }
        let action = gate.evaluate(preferences, now:uptime, mouse:mouse, keys:keys, quiet:quiet,
                                   fullScreen:protectedScreen, busy:busy(), locked:locked, displayAsleep:dark)
        switch action {
        case .none: break
        case .wake: wakeDisplay()
        case .notify(let wake):
            if wake { wakeDisplay() }
            notify()
        case .show:
            showing = true
            present()
        }
    }

    static func isFullScreen() -> Bool { fullScreen() }

    private static func fullScreen() -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String:Any]] else { return false }
        let screens = NSScreen.screens.compactMap { screen -> CGRect? in
            guard let number = screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber else { return nil }
            var bounds = CGDisplayBounds(number.uint32Value)
            bounds.origin.y += screen.safeAreaInsets.top
            bounds.size.height -= screen.safeAreaInsets.top
            return bounds.insetBy(dx:2,dy:2)
        }
        return windows.contains { window in
            guard window[kCGWindowOwnerPID as String] as? Int32 == app.processIdentifier,
                  let rect = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation:rect) else { return false }
            return screens.contains(where:frame.contains)
        }
    }

    private func wakeDisplay() {
        var id: IOPMAssertionID = 0
        if IOPMAssertionDeclareUserActivity(tr("奶蛙久置提醒", "Naifrog idle alert") as CFString, kIOPMUserActiveLocal, &id) == kIOReturnSuccess {
            DispatchQueue.main.asyncAfter(deadline:.now() + 2) { [id] in IOPMAssertionRelease(id) }
        }
    }

    private func notify() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        notified = true
        let content = UNMutableNotificationContent()
        content.title = tr("奶蛙在等你", "Naifrog is waiting")
        content.body = tr("电脑都要凉啦，回来看看吧。", "Your Mac's getting cold. Come back!")
        content.sound = .default
        let center = UNUserNotificationCenter.current()
        let request = UNNotificationRequest(identifier:Self.noticeID,content:content,trigger:nil)
        Task { [weak self] in
            let settings = await center.notificationSettings()
            guard self?.notified == true else { return }
            if settings.authorizationStatus == .denied {
                NSSound(named:"Tink")?.play()
                return
            }
            do { try await center.add(request) }
            catch { NSSound(named:"Tink")?.play() }
        }
    }
}
