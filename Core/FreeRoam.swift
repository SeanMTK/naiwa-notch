import Foundation

func easeSeat(_ a: Double, _ b: Double, _ t: Double) -> Double {
    let z = min(1, max(0, (t - a) / (b - a)))
    return z * z * (3 - 2 * z)
}
private func pulse(_ a: Double, _ b: Double, _ c: Double, _ d: Double, _ t: Double) -> Double {
    easeSeat(a, b, t) - easeSeat(c, d, t)
}

struct WanderPose {
    var x = 0.0
    var mirrored = false
    var facing = 0.0
    var rear = 0.0
    var lift = 0.0, tilt = 0.0, blink = 0.0, gaze = 0.0, gazeY = 0.0, up = 0.0, heel = 0.0
    var shadeEyes = 0.0
    var breath = 0.0, lean = 0.0, armSwing = 0.0, dip = 0.0
    var bellyPush = 0.0, sleepyLid = 0.0, happyEyes = 0.0
    var mouthOpen = 0.0, smile = 0.0, blush = 0.0, tearAlpha = 0.0
    var stretchSway = 0.0, coverMouth = 0.0, rubEye = 0.0, rubPhase = 0.0
    var feet = [0.0, 0.0], rise = [0.0, 0.0]
    mutating func stroll(_ t: Double, from: Double, to: Double, steps: Int, duration: Double) {
        let n = Double(steps)
        let p = min(n, max(0, t / duration * n))
        let i = min(steps - 1, Int(p))
        let u = p - Double(i)
        let offset = p < 1 ? 0.5 * p * p : p > n - 1 ? n - 1 - 0.5 * (n - p) * (n - p) : p - 0.5
        let spacing = (to - from) / (n - 1)
        x = from + spacing * offset
        let planted = Double(i)
        let stride = max(0, planted - 1) + (min(n - 1, planted + 1) - max(0, planted - 1)) * u * u * (3 - 2 * u)
        let swing = i % 2
        let support = 1 - swing
        feet[support] = (planted - offset) * spacing
        feet[swing] = (stride - offset) * spacing
        rise[swing] = 17 * pow(sin(.pi * u), 2)
        let ratio = feet[support] / WaterBreak.legLength
        dip = WaterBreak.legLength * (1 - sqrt(1 - ratio * ratio))
        armSwing = cos(.pi * p) * min(1, p, n - p)
        lean = -4.5 * min(1, p, n - p)
        tilt = 0.025 * sin(2 * Double.pi * p)
    }

    // Front = 0, profile = ±1, back = ±2. Mirroring preserves the original pixel art.
    var yaw: Double {
        get {
            let angle = rear > 0 ? 1 + asin(min(1, rear)) * 2 / .pi : asin(min(1, abs(facing))) * 2 / .pi
            return mirrored ? angle : -angle
        }
        set {
            facing = -abs(sin(newValue * .pi / 2))
            mirrored = newValue > 0
            rear = max(0, -cos(newValue * .pi / 2))
        }
    }

    enum Gesture { case stretch, idle, window, rest, fullStretch, yawn, peek }
    init(_ scene: Gesture, _ t: Double) {
        breath = sin(t * 2.55)
        func eyes(_ times: [Double]) -> Double {
            times.map { pulse($0 - 0.11, $0 - 0.015, $0 + 0.04, $0 + 0.165, t) }.max() ?? 0
        }
        switch scene {
        case .stretch:
            facing = -easeSeat(3.70, 4.27, t)
            dip = 7 * pulse(2.50, 2.65, 2.65, 2.90, t)
            lift = pulse(2.60, 3.02, 3.29, 3.76, t)
            heel = 7 * lift
            tilt = 0.085 * lift
            blink = eyes([2.64]) + pulse(2.85, 3.02, 3.32, 3.52, t)
            gaze = -easeSeat(3.45, 3.66, t)
        case .idle:
            gaze = 0.55 - 1.5 * easeSeat(0.47, 0.83, t) + 1.06 * easeSeat(3.07, 3.44, t)
            blink = eyes([0.39, 2.84, 3.17, 4.22])
            tilt = -0.254 * pulse(0.88, 1.52, 2.9, 3.64, t) + 0.038 * pulse(3.51, 3.75, 3.75, 4.38, t)
            lean = tilt * 21
            up = 0.54 * pulse(0.64, 1.34, 2.73, 3.35, t)
        case .rest:
            blink = eyes([1.7, 5.4, 8.9, 12.6])
        case .window:
            let turn = easeSeat(4.84, 5.54, t)
            facing = -easeSeat(0.02, 0.54, t) * cos(turn * Double.pi / 2)
            rear = sin(turn * Double.pi / 2)
            blink = eyes([0.24, 1.86, 3.87])
            gaze = -easeSeat(0, 0.22, t)
            up = easeSeat(4.28, 4.87, t)
            tilt += 0.17 * pulse(4.35, 4.83, 4.85, 5.33, t) - 0.20 * pulse(5.68, 6.20, 6.97, 7.61, t)
            heel = 14 * pulse(5.43, 5.99, 6.93, 7.41, t)
            lean += tilt * 44
            shadeEyes = pulse(5.24, 5.85, 6.93, 7.55, t)
        case .fullStretch:
            let squat = pulse(0.08, 0.56, 0.56, 0.92, t)
            let reach = pulse(0.58, 1.48, 2.65, 3.42, t)
            let peakHold = pulse(1.25, 1.65, 2.55, 2.95, t)
            let rebound = pulse(3.22, 3.48, 3.48, 3.92, t)
            dip = 11.5 * squat + 6.5 * rebound
            heel = 12.0 * easeSeat(0.85, 1.52, t) * (1 - easeSeat(2.68, 3.30, t))
            lift = reach * 1.12
            stretchSway = sin((t - 1.4) * 5.2) * 0.065 * peakHold
            bellyPush = easeSeat(0.70, 1.45, t) * (1 - easeSeat(2.65, 3.38, t))
            up = 0.62 * reach
            tilt = stretchSway + 0.06 * squat
            lean = stretchSway * 26 - 3 * squat
            happyEyes = easeSeat(0.42, 0.78, t) * (1 - easeSeat(3.38, 3.72, t))
            blink = max(happyEyes, eyes([3.95, 4.24]))
            smile = 0.85 * peakHold + 0.35 * reach
            blush = 0.55 * reach
            breath = sin(t * 2.4) * (1 - 0.5 * reach) + 0.8 * peakHold
        case .yawn:
            yaw = -0.14
            let drowsy = pulse(0.10, 0.75, 4.35, 4.82, t)
            let yawnRise = easeSeat(0.88, 1.58, t) * (1 - easeSeat(2.65, 3.38, t))
            let yawnPeak = pulse(1.30, 1.75, 2.55, 3.05, t)
            let cover = easeSeat(0.82, 1.38, t) * (1 - easeSeat(2.85, 3.45, t))
            let rub = easeSeat(3.45, 3.78, t) * (1 - easeSeat(4.32, 4.65, t))
            sleepyLid = 0.62 * drowsy * (1 - 0.65 * yawnRise) + 0.45 * rub
            blink = max(easeSeat(1.18, 1.62, t) * (1 - easeSeat(2.70, 3.18, t)), eyes([0.45, 4.72, 4.98]))
            mouthOpen = yawnRise
            coverMouth = cover
            rubEye = rub
            rubPhase = t * 11.5
            up = 0.42 * yawnRise - 0.14 * rub
            tilt = -0.13 * yawnRise + 0.10 * rub + 0.04 * sin(t * 2.1) * drowsy
            lean = -10.5 * yawnRise + 6.5 * rub
            dip = 4.0 * yawnRise + 3.0 * rub
            blush = 0.42 * yawnPeak + 0.25 * rub
            tearAlpha = 0.85 * pulse(1.75, 2.25, 3.65, 4.25, t)
            bellyPush = 0.35 * yawnPeak
        case .peek:
            let turnToUser = easeSeat(1.45, 2.25, t)
            let turnBack = easeSeat(4.48, 5.18, t)
            let facingUser = turnToUser * (1 - turnBack)
            yaw = -0.86 * (1 - facingUser)
            let eyePrePeek = easeSeat(0.92, 1.22, t) * (1 - easeSeat(1.65, 2.10, t))
            let eyeLookAway = easeSeat(4.18, 4.46, t) * (1 - easeSeat(4.92, 5.20, t))
            gaze = 1.45 * eyePrePeek - 1.25 * eyeLookAway
            gazeY = -0.25 * eyeLookAway
            let freezeJolt = pulse(0.88, 0.98, 0.98, 1.18, t)
            let stareTilt = easeSeat(2.05, 2.48, t) * (1 - easeSeat(4.10, 4.45, t))
            tilt = 0.21 * stareTilt
            lean = 7.5 * stareTilt - 3.0 * freezeJolt
            dip = 4.5 * freezeJolt + 2.0 * stareTilt
            blink = eyes([0.42, 3.22, 4.40])
            blush = 0.40 * stareTilt
            let holdBreath = pulse(0.90, 1.05, 1.65, 2.00, t)
            breath = sin(t * 2.55) * (1 - 0.8 * holdBreath)
        }
    }
}

enum RoamAction: CaseIterable {
    case leaving, wait, walk, idle, window, stretch, yawn, peek, returning, water, exercise, bed

    static let randomWeights: [(Self, Int)] = [
        (.walk, 30), (.window, 25), (.idle, 20),
        (.stretch, 10), (.yawn, 10), (.peek, 5)
    ]

    static func random(excluding last: Self?) -> Self {
        let eligible = randomWeights.filter { $0.0 != last }
        var pick = Int.random(in: 0..<eligible.reduce(0) { $0 + $1.1 })
        for (action, weight) in eligible {
            if pick < weight { return action }
            pick -= weight
        }
        return eligible[0].0
    }
}

enum RoamFrame {
    case standing(WanderPose)
    case chair(WaterBreak)
    case water(WaterBreak)
    case exercise(DumbbellFly)
}

/// Positions use the same full-room art units as the bed and dumbbell animations.
/// Only the approach is variable. Use the original gesture at each destination.
struct RoamMotion {
    let action: RoamAction
    let from, target, gap, duration: Double
    let steps: Int
    let walkTime: Double
    let turnTime: Double
    let startYaw: Double
    let settleTime, finalYaw: Double
    var arrival: Double { walkTime + turnTime + settleTime }
    var direction: Double { target > from ? 1 : -1 }

    init(_ action: RoamAction, from x: Double, gap: Double, yaw: Double = 0, destination: Double? = nil) {
        self.action = action
        self.from = x
        self.gap = gap
        self.startYaw = yaw
        let right = 786 + gap
        let chair = right + 384
        let gesture: Double
        switch action {
        case .leaving:
            target = x
            gesture = 3.15
        case .wait:
            target = x
            gesture = Double.random(in: 5...15)
        case .walk:
            let left = x > chair - 300 || (x > 600 && Bool.random())
            let candidate =
                left ? Double.random(in: 300...max(300, x - 245)) : Double.random(in: min(chair, x + 245)...chair)
            target = destination ?? candidate
            gesture = 0.65
        case .idle:
            target = x
            gesture = 4.6
        case .stretch:
            target = x
            gesture = 4.6
        case .yawn:
            target = x
            gesture = 5.2
        case .peek:
            target = x
            gesture = 5.6
        case .window:
            target = 361
            gesture = 3.11
        case .returning:
            target = chair
            gesture = 0.97
        case .water:
            target = right + 174
            gesture = 6.76 - 3.23
        case .exercise:
            target = DumbbellFly.rackCenterX
            let fly = DumbbellFly(at: 0, gapUnits: gap)
            gesture = fly.tTurnRightEnd - fly.tWalkOutEnd
        case .bed:
            target = BedtimeSleep.bedStandX
            gesture = 0
        }
        let distance = abs(target - x)
        steps = max(2, Int((distance / 43).rounded()) + 1)
        let fast = action == .returning || action == .water || action == .exercise || action == .bed
        walkTime = distance < 1 ? 0 : Double(steps) * (fast ? 0.18 : action == .window ? 0.354 : 0.374)
        turnTime = walkTime == 0 ? 0 : (fast ? 0.28 : 0.54)
        let incoming = walkTime == 0 ? yaw : (target > x ? 1.0 : -1.0)
        switch action {
        case .window, .water, .bed, .exercise: finalYaw = -1
        case .returning: finalYaw = 1
        case .idle, .stretch: finalYaw = 0
        case .yawn: finalYaw = -0.14
        case .peek: finalYaw = -0.86
        default: finalYaw = incoming
        }
        settleTime = abs(finalYaw - incoming) > 0.01 ? (fast ? 0.32 : 0.46) : 0
        duration = walkTime + turnTime + settleTime + gesture
    }

    private func walking(at time: Double) -> WanderPose {
        var p = WanderPose(.rest, time)
        let turn = turnTime > 0 ? easeSeat(0, turnTime, time) : 1
        let heading = walkTime == 0 ? finalYaw : direction
        // Back-facing poses have two equivalent angles. Turn toward the nearer side.
        let initial = startYaw == -2 && heading > 0 ? 2 : startYaw
        var yaw = walkTime == 0 ? initial : initial + (direction - initial) * turn
        if settleTime > 0 {
            yaw += (finalYaw - yaw) * easeSeat(turnTime + walkTime, arrival, time)
        }
        p.yaw = yaw
        if walkTime > 0 {
            p.stroll(time - turnTime, from: 0, to: -abs(target - from), steps: steps, duration: walkTime)
            p.x = from - direction * p.x
        } else {
            p.x = target
        }
        return p
    }

    func position(at time: Double) -> Double {
        time >= arrival ? target : walking(at: time).x
    }

    func frame(at time: Double) -> RoamFrame {
        let t = time - arrival
        if t < 0 {
            var p = walking(at: time)
            if action == .window {
                p.up = easeSeat(-0.51, 0.08, t)
                p.tilt += 0.17 * easeSeat(-0.44, 0.04, t)
            }
            return .standing(p)
        }
        var p: WanderPose
        switch action {
        case .leaving:
            if t < 1.30 { return .chair(WaterBreak(at: t, pushOff: true)) }
            p = WanderPose(.stretch, t + 1.25)
        case .returning: return .chair(WaterBreak(at: 9.03 + t))
        case .water: return .water(WaterBreak(at: 3.23 + t))
        case .exercise:
            let fly = DumbbellFly(at: 0, gapUnits: gap)
            return .exercise(DumbbellFly(at: fly.tWalkOutEnd + t, gapUnits: gap))
        case .idle: p = WanderPose(.idle, t)
        case .stretch: p = WanderPose(.fullStretch, t)
        case .yawn: p = WanderPose(.yawn, t)
        case .peek: p = WanderPose(.peek, t)
        case .window: p = WanderPose(.window, 4.79 + t)
        case .wait, .walk, .bed:
            p = WanderPose(.rest, t)
            let yaw = action == .wait ? startYaw * (1 - easeSeat(0.35, 1.1, t)) : direction * (1 - easeSeat(0, 0.60, t))
            p.yaw = yaw
        }
        p.x = target
        return .standing(p)
    }
}

/// Ordinary free roam (wait/walk/idle/window) advances only while the room is visible,
/// preserving position and yaw across hides. Committed actions (leaving/returning/bed/water/exercise)
/// settle cleanly if the room closes or switches pages so seat and sleep transitions always complete.
/// A question holds the current motion in place, so ignoring it can resume the same stride and destination.
struct RoamSession {
    private(set) var motion: RoamMotion?
    private(set) var time = 0.0
    private(set) var question: Double?
    private var last: RoamAction?
    var away: Bool { motion != nil }
    var enabled: Bool {
        switch motion?.action {
        case nil, .walk, .idle, .window, .stretch, .yawn, .peek, .wait: return true
        default: return false
        }
    }
    var isTransitioning: Bool { motion != nil && !enabled }
    var position: Double? { motion?.position(at:time) }
    var frame: RoamFrame? {
        guard let motion else { return nil }
        guard let question else { return motion.frame(at:time) }
        var p = WanderPose(.rest, question)
        p.x = motion.position(at:time)
        if case let .standing(original) = motion.frame(at:time) {
            let amount = 1 - easeSeat(0,0.22,question) + easeSeat(2.94,3.18,question)
            p.yaw = original.yaw * amount
            p.tilt = 0.09 * (1-amount)
        }
        return .standing(p)
    }

    mutating func ask() { if enabled { question = 0 } }
    mutating func cancelQuestion() { question = nil }

    /// Completes an in-flight committed action immediately without rendering intermediate frames.
    /// Ordinary free roam (wait/walk/idle/window) stays paused with its position and yaw intact.
    mutating func settle() -> RoamAction? {
        question = nil
        guard let motion, !enabled else { return nil }
        return advance(max(0, motion.duration - time))
    }

    mutating func start(_ action: RoamAction, gap: Double) {
        let current = position ?? 786 + gap + 384
        var yaw = 0.0
        switch frame {
        case .water: yaw = -1
        case .exercise: yaw = 1
        case .standing(let p): yaw = p.yaw
        default: break
        }
        if RoamAction.randomWeights.contains(where: { $0.0 == action }) { last = action }
        motion = RoamMotion(action, from:current, gap:gap, yaw:yaw)
        time = 0
        question = nil
    }

    mutating func advance(_ delta: Double) -> RoamAction? {
        if let age = question {
            question = age + delta >= 3.18 ? nil : age + delta
            return nil
        }
        guard let motion else { return nil }
        time = min(motion.duration,time+delta)
        guard time >= motion.duration else { return nil }
        switch motion.action {
        case .returning, .bed:
            let result = motion.action
            self = RoamSession()
            return result
        case .wait:
            start(.random(excluding:last), gap:motion.gap)
        default:
            start(.wait, gap:motion.gap)
        }
        return nil
    }
}
