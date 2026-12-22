import AppKit

@main struct BreakoutTests {
    @MainActor static func main() throws {
        let suite = "breakout-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let old =
            #"{"enabled":true,"minutes":17,"resetOnKeyboard":false,"sleepProtection":true,"sleepStart":1275,"sleepEnd":525}"#
        defaults.set(Data(old.utf8), forKey: "idle.preferences.v1")
        var prefs = IdlePreferences.load(from: defaults)
        precondition(
            !prefs.muteKnocks && prefs.minutes == 17 && prefs.enabled && !prefs.resetOnKeyboard
                && prefs.sleepStart == 1275)
        prefs.muteKnocks = true
        prefs.save(to: defaults)
        precondition(IdlePreferences.load(from: defaults) == prefs)
        let geometry = BreakoutStage(
            size: CGSize(width: 1440, height: 900), doorway: CGPoint(x: 988, y: 206), smallHeight: 67)
        var show = BreakoutShow()
        func sample(_ t: Double) -> BreakoutFrame { show.frame(at: t, stage: geometry) }
        precondition(sample(0).hopTime == 0 && sample(0.5).hopTime! > 0)
        precondition(sample(0.9).hopTime == nil && !sample(0.9).usesOverlay)
        precondition(abs(sample(1.2).box.midX - geometry.doorway.x) < 0.001)
        precondition(sample(1.2).usesOverlay && sample(3).box == geometry.destination)
        precondition(sample(3.83).knock > 0.99 && sample(4.39).knock > 0.99)
        precondition(sample(5.5).bubble == "抓到你玩手机了！" && sample(5.5).tilt > 0.99)
        precondition(sample(5.5 + BreakoutShow.period).bubble == "电脑都要凉啦")
        precondition(sample(6).opening == 0 && sample(1).opening == 1)
        var cues: [Int] = []
        for frame in 0...395 {
            if let cue = show.sound(at: Double(frame) / 30, muted: false) { cues.append(cue) }
        }
        precondition(cues == [0, 1, 0, 1])
        var stalled = BreakoutShow()
        precondition(stalled.sound(at: 4.2, muted: false) == nil)
        precondition(stalled.sound(at: 4.4, muted: false) == 1)
        precondition(stalled.sound(at: 4.42, muted: false) == nil)
        var silent = BreakoutShow()
        for frame in 0...395 { precondition(silent.sound(at: Double(frame) / 30, muted: true) == nil) }
        for time in [0.2, 0.8, 1.5, 2.7, 3.83, 5.8, 27.8] {
            var returning = BreakoutShow()
            let box = returning.frame(at: time, stage: geometry).box
            returning.requestReturn(at: time)
            returning.requestReturn(at: time + 0.3)
            precondition(returning.frame(at: time, stage: geometry).box == box)
            precondition(returning.sound(at: time + 0.1, muted: false) == nil)
            precondition(returning.frame(at: time + 1.21, stage: geometry).finished)
        }
        let canvas = StageCanvas(geometry: geometry)
        canvas.update(sample(3.83))
        precondition(canvas.hits(geometry.destination.centerPoint) && !canvas.hits(.zero))
        precondition(
            canvas.hits(
                CGPoint(
                    x: geometry.destination.midX - geometry.destination.height * 0.40,
                    y: geometry.destination.minY + geometry.destination.height * 0.35)))
        canvas.update(sample(1.2))
        precondition(!canvas.hits(geometry.destination.centerPoint))
        precondition(canvas.hits(sample(1.2).box.centerPoint))
        for index in 0...1 {
            let data = KnockSound.wav(index)
            precondition(data.count > 8000 && NSSound(data: data) != nil)
        }
        precondition(KnockSound.wav(0) != KnockSound.wav(1))
        print("PASS legacy mute, exact poses, two taps per loop, mute, early returns, moving hit targets and WAV")
    }
}

extension CGRect {
    fileprivate var centerPoint: CGPoint { CGPoint(x: midX, y: midY) }
}
