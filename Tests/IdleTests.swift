import Foundation

@main struct IdleTests {
    static func main() throws {
        var prefs = IdlePreferences()
        precondition(!prefs.enabled && prefs.resetOnKeyboard)
        prefs.enabled = true
        prefs.minutes = 3
        precondition(prefs.quiet(at: 1320) && prefs.quiet(at: 419) && !prefs.quiet(at: 480))
        prefs.sleepStart = 720
        prefs.sleepEnd = 780
        precondition(prefs.quiet(at: 779) && !prefs.quiet(at: 781))
        let suite = "idle-test-\(UUID())"
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        prefs.save(to: defaults)
        precondition(IdlePreferences.load(from: defaults) == prefs)
        var gate = IdleGate()
        func tick(_ time: Double, mouse: Double = 3000, keys: Double = 3000,
                  full: Bool = false, busy: Bool = false, quiet: Bool = false,
                  locked: Bool = false, dark: Bool = false) -> IdleGate.Action {
            gate.evaluate(prefs, now:time, mouse:mouse, keys:keys, quiet:quiet, fullScreen:full,
                          busy:busy, locked:locked, displayAsleep:dark)
        }
        gate.reset(at: 100)
        precondition(tick(278) == .none && tick(280, mouse:1) == .none)
        precondition(tick(460, keys:2) == .none)
        prefs.resetOnKeyboard = false
        precondition(tick(461, keys:2, busy:true) == .none)
        precondition(tick(462, keys:3) == .show)
        precondition(tick(464) == .none)
        gate.reset(at:500)
        precondition(tick(680, full:true) == .none && tick(681) == .none)
        precondition(tick(900, quiet:true) == .none && tick(901) == .none)
        precondition(tick(1100, locked:true, dark:true) == .notify(wake:true))
        precondition(tick(1101, locked:true, dark:true) == .none)
        precondition(tick(1102, mouse:0, keys:0) == .show)
        gate.reset(at:1150)
        precondition(tick(1350, dark:true) == .wake)
        precondition(tick(1351, dark:true) == .none)
        precondition(tick(1353, locked:true) == .notify(wake:false))
        precondition(tick(1354, quiet:true) == .none && tick(1355) == .none)
        precondition(tick(1600, dark:true) == .wake && tick(1601) == .show)
        gate.reset(at:1700)
        precondition(tick(1900, locked:true) == .notify(wake:false))
        precondition(tick(1901, busy:true) == .none && tick(1902, keys:0) == .show)
        gate.reset(at:1903)
        precondition(tick(1920) == .none)
        prefs.enabled = false
        precondition(tick(2100) == .none)
        var motion = ReturnGesture()
        precondition(!motion.moved(at:0) && !motion.moved(at:1))
        for i in 1...9 { precondition(!motion.moved(at:1 + Double(i)/20)) }
        precondition(motion.moved(at:1.51))
        let stage = BreakoutStage(size:CGSize(width:1440,height:900),
                                   doorway:CGPoint(x:988,y:189), smallHeight:65)
        let area = stage.destination.width * stage.destination.height / (1440 * 900)
        precondition((0.30...0.40).contains(area))
        let entry = stage.approach(0)
        precondition(abs(entry.midX - 988) < 0.01 && abs(entry.maxY - 189) < 0.01)
        precondition(stage.approach(1) == stage.destination)
        precondition(stage.approach(0.5).height < (stage.destination.height + 65) / 2)
        print("PASS idle threshold, input, sleep, fullscreen, one-shot wake, lock/unlock, dismissal and handoff geometry")
    }
}
