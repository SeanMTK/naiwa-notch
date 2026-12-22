import Foundation

// Unified full-room top-down coordinates (left: 0..<786, walkway: 786..<786+gapUnits, right: 786+gapUnits..<1516+gapUnits).
// Strict rigid-limb kinematics: both legs and arms keep exact original sprite lengths with zero stretching or squashing.
struct DumbbellFly {
    // MARK: - Tunable Timeline Constants (Target total ~13.8s at 60fps)
    static let hopDownDuration: TimeInterval = 0.68
    static let turnLeftDuration: TimeInterval = 0.36
    static let walkStepDuration: TimeInterval = 0.155
    static let turnToRackDuration: TimeInterval = 0.34
    static let reachRackDuration: TimeInterval = 0.38
    static let liftOffDuration: TimeInterval = 0.36
    static let turnToFrontDuration: TimeInterval = 0.54

    // Rep 1 biomechanics (concentric faster than controlled eccentric)
    static let rep1LiftDuration: TimeInterval = 0.85
    static let rep1HoldDuration: TimeInterval = 0.40
    static let rep1LowerDuration: TimeInterval = 1.10

    // Rep 2 biomechanics (fatigued progression: slower lift, heavier peak tremor, exhale at bottom)
    static let rep2LiftDuration: TimeInterval = 0.98
    static let rep2HoldDuration: TimeInterval = 0.42
    static let rep2LowerDuration: TimeInterval = 1.10
    static let rep2ExhaleDuration: TimeInterval = 0.22

    // Return to rack & walk back to chair
    static let turnBackToRackDuration: TimeInterval = 0.50
    static let placeRackDuration: TimeInterval = 0.38
    static let catchBreathDuration: TimeInterval = 0.28
    static let turnRightDuration: TimeInterval = 0.32
    static let hopUpDuration: TimeInterval = 0.66

    // MARK: - Tunable Biomechanical & Expression Constants
    // Abduction angle measured from vertical straight-down (0 = straight down, pi/2 = strictly shoulder horizontal)
    static let restAbduction: CGFloat = 25 * .pi / 180        // hanging cleanly outside thighs
    static let rep1PeakAbduction: CGFloat = 83 * .pi / 180    // shoulder-level lateral raise (no shrugging)
    static let rep2PeakAbduction: CGFloat = 80 * .pi / 180    // slightly lower peak due to fatigue
    static let restDumbbellTilt: CGFloat = 32 * .pi / 180     // natural downward wrist rest at thighs
    static let peakDumbbellTilt: CGFloat = 74 * .pi / 180     // neutral wrist slightly pitched forward at top

    // Concentric muscular resistance exponents (higher = heavier deceleration into peak)
    static let rep1ConcentricResistance: CGFloat = 2.35
    static let rep2ConcentricResistance: CGFloat = 2.75

    // Loaded peak contraction micro-tremor (1-2px equivalent)
    static let rep1TremorAngle: CGFloat = 0.017
    static let rep2TremorAngle: CGFloat = 0.026
    static let rep1TremorPx: CGFloat = 1.3
    static let rep2TremorPx: CGFloat = 2.0
    static let rep1TremorFrequency: CGFloat = 44.0
    static let rep2TremorFrequency: CGFloat = 50.0

    // Speech bubble exact copy & timing offsets
    static let bubbleText = tr("希望这次斜方肌不要再变大了", "Hope my traps don't get any bigger.")
    static let bubblePopDelayAfterRep1Lift: TimeInterval = 0.06
    static let bubblePopDuration: TimeInterval = 0.28
    static let bubbleFadeLeadBeforeRep2LowerEnd: TimeInterval = 0.12
    static let bubbleFadeTailAfterRep2End: TimeInterval = 0.14

    // MARK: - Room & Character Anchors
    static let leftWidth: CGFloat = 786
    static let rightWidth: CGFloat = 730
    static let chairPatchLocal = WaterBreak.chairPatch
    static let spriteLocal = WaterBreak.sprite
    static let shoulder = WaterBreak.shoulder
    static let thigh = WaterBreak.thigh
    static let hand = WaterBreak.hand
    static let toe = WaterBreak.toe
    static let armLength = WaterBreak.armLength
    static let legLength = WaterBreak.legLength
    static let floorY = WaterBreak.floorY

    // Dumbbell rack source rects (in bedAndRack = full-room coordinates)
    static let rightDumbbellRect = CGRect(x: 651, y: 132, width: 104, height: 50)
    static let emptyRackPatchRect = CGRect(x: 540, y: 132, width: 214, height: 50)
    static let leftRackGrip = CGPoint(x: 590, y: 157)
    static let rightRackGrip = CGPoint(x: 703, y: 157)
    static let rackCenterX: CGFloat = 646.5

    let time: TimeInterval
    let gapUnits: CGFloat

    init(at time: TimeInterval, gapUnits: CGFloat = 146) {
        self.time = time
        self.gapUnits = gapUnits
    }

    var rightOriginX: CGFloat { Self.leftWidth + gapUnits }
    var fullRoomWidth: CGFloat { Self.leftWidth + gapUnits + Self.rightWidth }
    var chairLandX: CGFloat { rightOriginX + 384 }
    var walkDist: CGFloat { max(50, chairLandX - Self.rackCenterX) }
    var fullStrides: Int { max(8, Int((walkDist / 54).rounded())) }
    var strideLen: CGFloat { walkDist / CGFloat(fullStrides) }
    var totalSteps: CGFloat { CGFloat(fullStrides + 1) }
    var walkDur: TimeInterval { TimeInterval(fullStrides + 1) * Self.walkStepDuration }

    // MARK: - Computed Timeline Milestones
    var tHopDownEnd: TimeInterval { Self.hopDownDuration }
    var tTurnLeftEnd: TimeInterval { tHopDownEnd + Self.turnLeftDuration }
    var tWalkOutEnd: TimeInterval { tTurnLeftEnd + walkDur }
    var tTurnToRackEnd: TimeInterval { tWalkOutEnd + Self.turnToRackDuration }
    var tReachRackEnd: TimeInterval { tTurnToRackEnd + Self.reachRackDuration }
    var tLiftOffEnd: TimeInterval { tReachRackEnd + Self.liftOffDuration }
    var tTurnToFrontEnd: TimeInterval { tLiftOffEnd + Self.turnToFrontDuration }

    var tRep1LiftEnd: TimeInterval { tTurnToFrontEnd + Self.rep1LiftDuration }
    var tRep1HoldEnd: TimeInterval { tRep1LiftEnd + Self.rep1HoldDuration }
    var tRep1End: TimeInterval { tRep1HoldEnd + Self.rep1LowerDuration }

    var tRep2LiftEnd: TimeInterval { tRep1End + Self.rep2LiftDuration }
    var tRep2HoldEnd: TimeInterval { tRep2LiftEnd + Self.rep2HoldDuration }
    var tRep2LowerEnd: TimeInterval { tRep2HoldEnd + Self.rep2LowerDuration }
    var tRep2End: TimeInterval { tRep2LowerEnd + Self.rep2ExhaleDuration }

    var tTurnBackToRackEnd: TimeInterval { tRep2End + Self.turnBackToRackDuration }
    var tPlaceRackEnd: TimeInterval { tTurnBackToRackEnd + Self.placeRackDuration }
    var tCatchBreathEnd: TimeInterval { tPlaceRackEnd + Self.catchBreathDuration }
    var tTurnRightEnd: TimeInterval { tCatchBreathEnd + Self.turnRightDuration }
    var tWalkBackEnd: TimeInterval { tTurnRightEnd + walkDur }
    var duration: TimeInterval { tWalkBackEnd + Self.hopUpDuration }

    // MARK: - Biomechanical Easing Curves
    private func smoothstep(_ start: TimeInterval, _ end: TimeInterval) -> CGFloat {
        let x = min(1, max(0, (time - start) / max(0.0001, end - start)))
        return x * x * (3 - 2 * x)
    }

    /// Accelerates smoothly off the thigh then decelerates against gravity/deltoid tension toward shoulder level.
    private func concentricEase(_ p: CGFloat, resistance: CGFloat) -> CGFloat {
        let x = min(1, max(0, p))
        let softStart = x * x * (3 - 2 * x)
        let resist = 1 - pow(1 - x, resistance)
        let blend = min(1, x / 0.22)
        return softStart * (1 - blend) + resist * blend
    }

    /// Controlled eccentric lowering against gravity with cushioned deceleration at the bottom.
    private func eccentricEase(_ p: CGFloat) -> CGFloat {
        let x = min(1, max(0, p))
        return x * x * x * (x * (x * 6 - 15) + 10)
    }

    // MARK: - Macro Phase State
    var active: CGFloat { smoothstep(0.04, 0.18) - smoothstep(duration - 0.18, duration - 0.04) }
    var seated: CGFloat { 1 - smoothstep(0.18, tHopDownEnd - 0.04) + smoothstep(tWalkBackEnd + 0.04, duration - 0.10) }
    private var landing: CGFloat { smoothstep(0.20, tHopDownEnd) }
    private var jump: CGFloat { smoothstep(tWalkBackEnd + 0.02, duration - 0.08) }
    var grounded: CGFloat { landing - jump }

    /// True 3D turntable yaw: 0 = right, pi/2 = front, pi = left, 3pi/2 = facing dumbbell rack (back view), 5pi/2 = front, 2pi = right.
    var turn: CGFloat {
        let a = CGFloat.pi * smoothstep(tHopDownEnd, tTurnLeftEnd)
        let b = (CGFloat.pi / 2) * smoothstep(tWalkOutEnd, tTurnToRackEnd)
        let c = CGFloat.pi * smoothstep(tLiftOffEnd, tTurnToFrontEnd)
        let d = -CGFloat.pi * smoothstep(tRep2End, tTurnBackToRackEnd)
        let e = (CGFloat.pi / 2) * smoothstep(tCatchBreathEnd, tTurnRightEnd)
        return a + b + c + d + e
    }
    var facing: CGFloat { cos(turn) }
    var front: CGFloat { sin(turn) }

    // Walking state (rigid zero-slip alternating footfalls)
    private var isWalking: Bool {
        (time >= tTurnLeftEnd && time < tWalkOutEnd) || (time >= tTurnRightEnd && time < tWalkBackEnd)
    }

    private var walkStep: CGFloat {
        if time < tTurnLeftEnd { return 0 }
        if time < tWalkOutEnd {
            return min(totalSteps, max(0, CGFloat((time - tTurnLeftEnd) / Self.walkStepDuration)))
        }
        if time < tTurnRightEnd { return totalSteps }
        return min(totalSteps, max(0, CGFloat((time - tTurnRightEnd) / Self.walkStepDuration)))
    }

    private var walkDistance: CGFloat {
        let s = walkStep
        let n = CGFloat(fullStrides)
        if s < 1 { return strideLen * s * s / 2 }
        if s > n { return strideLen * (n - (n + 1 - s) * (n + 1 - s) / 2) }
        return strideLen * (s - 0.5)
    }

    private var walkSupport: CGFloat {
        let n = CGFloat(fullStrides)
        let index = min(n, floor(walkStep))
        return index * strideLen - walkDistance
    }

    var rackEmpty: Bool { time >= tReachRackEnd && time <= tPlaceRackEnd }
    var holdingDumbbells: Bool { time >= tReachRackEnd && time <= tPlaceRackEnd }

    /// Upper-body forward lean toward the rack when picking up or putting down (legs stay straight & locked).
    var rackLean: CGFloat {
        let grabLean = smoothstep(tTurnToRackEnd, tReachRackEnd) - smoothstep(tReachRackEnd, tLiftOffEnd)
        let placeLean = smoothstep(tTurnBackToRackEnd, tPlaceRackEnd) - smoothstep(tPlaceRackEnd, tCatchBreathEnd)
        return max(0, min(1, grabLean + placeLean))
    }

    var rackReach: CGFloat { rackLean }

    private var liftOffArc: CGFloat {
        if time >= tReachRackEnd && time < tLiftOffEnd {
            let p = CGFloat((time - tReachRackEnd) / Self.liftOffDuration)
            return sin(min(CGFloat(1), p * 1.4) * CGFloat.pi)
        }
        if time >= tTurnBackToRackEnd && time < tPlaceRackEnd {
            let p = CGFloat((time - tTurnBackToRackEnd) / Self.placeRackDuration)
            return sin(max(CGFloat(0), (p - 0.25) / 0.75) * CGFloat.pi)
        }
        return 0
    }

    // MARK: - Lateral Raise Biomechanical State
    struct FlyState {
        let abduction: CGFloat
        let liftFactor: CGFloat
        let tremorAngle: CGFloat
        let tremorY: CGFloat
        let repNumber: Int
        let fatigue: CGFloat
        let torsoCompensate: CGFloat
        let exhale: CGFloat
    }

    var flyState: FlyState {
        // Rep 1
        if time >= tTurnToFrontEnd && time < tRep1End {
            if time < tRep1LiftEnd {
                let p = CGFloat((time - tTurnToFrontEnd) / Self.rep1LiftDuration)
                let f = concentricEase(p, resistance: Self.rep1ConcentricResistance)
                let abd = Self.restAbduction + (Self.rep1PeakAbduction - Self.restAbduction) * f
                return FlyState(abduction: abd, liftFactor: f, tremorAngle: 0, tremorY: 0,
                                repNumber: 1, fatigue: 0.55 * f, torsoCompensate: 0.14 * f, exhale: 0)
            } else if time < tRep1HoldEnd {
                let p = CGFloat((time - tRep1LiftEnd) / Self.rep1HoldDuration)
                let env = sin(p * .pi)
                let osc = sin(CGFloat(time) * Self.rep1TremorFrequency)
                return FlyState(abduction: Self.rep1PeakAbduction, liftFactor: 1,
                                tremorAngle: env * osc * Self.rep1TremorAngle,
                                tremorY: env * osc * Self.rep1TremorPx,
                                repNumber: 1, fatigue: 0.62, torsoCompensate: 0.18, exhale: 0)
            } else {
                let p = CGFloat((time - tRep1HoldEnd) / Self.rep1LowerDuration)
                let f = 1 - eccentricEase(p)
                let abd = Self.restAbduction + (Self.rep1PeakAbduction - Self.restAbduction) * f
                return FlyState(abduction: abd, liftFactor: f, tremorAngle: 0, tremorY: 0,
                                repNumber: 1, fatigue: 0.25 + 0.37 * f, torsoCompensate: 0.14 * f, exhale: 0)
            }
        }
        // Rep 2 (fatigued progression)
        if time >= tRep1End && time < tRep2End {
            if time < tRep2LiftEnd {
                let p = CGFloat((time - tRep1End) / Self.rep2LiftDuration)
                let f = concentricEase(p, resistance: Self.rep2ConcentricResistance)
                let abd = Self.restAbduction + (Self.rep2PeakAbduction - Self.restAbduction) * f
                let earlyTremor = max(0, (f - 0.72) / 0.28) * sin(CGFloat(time) * Self.rep2TremorFrequency) * 0.55
                return FlyState(abduction: abd, liftFactor: f,
                                tremorAngle: earlyTremor * Self.rep2TremorAngle,
                                tremorY: earlyTremor * Self.rep2TremorPx,
                                repNumber: 2, fatigue: 0.35 + 0.65 * f,
                                torsoCompensate: sin(f * .pi * 0.75), exhale: 0)
            } else if time < tRep2HoldEnd {
                let p = CGFloat((time - tRep2LiftEnd) / Self.rep2HoldDuration)
                let env = 0.45 + 0.55 * sin(p * .pi)
                let osc = sin(CGFloat(time) * Self.rep2TremorFrequency)
                return FlyState(abduction: Self.rep2PeakAbduction, liftFactor: 1,
                                tremorAngle: env * osc * Self.rep2TremorAngle,
                                tremorY: env * osc * Self.rep2TremorPx,
                                repNumber: 2, fatigue: 1.0, torsoCompensate: 1.0, exhale: 0)
            } else if time < tRep2LowerEnd {
                let p = CGFloat((time - tRep2HoldEnd) / Self.rep2LowerDuration)
                let f = 1 - eccentricEase(p)
                let abd = Self.restAbduction + (Self.rep2PeakAbduction - Self.restAbduction) * f
                return FlyState(abduction: abd, liftFactor: f, tremorAngle: 0, tremorY: 0,
                                repNumber: 2, fatigue: 0.50 + 0.50 * f, torsoCompensate: 0.7 * f, exhale: 0)
            } else {
                let p = CGFloat((time - tRep2LowerEnd) / Self.rep2ExhaleDuration)
                let sigh = sin(p * .pi)
                return FlyState(abduction: Self.restAbduction, liftFactor: 0, tremorAngle: 0, tremorY: 0,
                                repNumber: 2, fatigue: 0.45 * (1 - p * 0.5), torsoCompensate: -0.35 * sigh, exhale: sigh)
            }
        }
        // Gradual recovery while putting dumbbells back and catching breath
        let residualFatigue: CGFloat = (time >= tRep2End && time < tCatchBreathEnd)
            ? 0.25 * (1 - smoothstep(tRep2End, tCatchBreathEnd))
            : 0
        return FlyState(abduction: Self.restAbduction, liftFactor: 0, tremorAngle: 0, tremorY: 0,
                        repNumber: 0, fatigue: residualFatigue, torsoCompensate: 0, exhale: 0)
    }

    // MARK: - Sweat Drops & Speech Bubble State
    struct SweatDrop {
        let offset: CGPoint
        let alpha: CGFloat
        let scale: CGFloat
    }

    var sweatDrops: [SweatDrop] {
        guard front > 0.7 else { return [] }
        let vis = min(1, (front - 0.7) / 0.3)
        let specs: [(start: TimeInterval, dur: TimeInterval, x0: CGFloat, y0: CGFloat, dx: CGFloat, dy: CGFloat, sc: CGFloat)] = [
            (tRep2LiftEnd - 0.45, 1.45, -42, -25, -8, 32, 1.08),
            (tRep2LiftEnd - 0.05, 1.25,  42, -20,  7, 26, 0.92)
        ]
        var drops: [SweatDrop] = []
        for s in specs {
            if time >= s.start && time <= s.start + s.dur {
                let p = CGFloat((time - s.start) / s.dur)
                let fadeIn = min(1, p / 0.16)
                let fadeOut = min(1, (1 - p) / 0.28)
                drops.append(SweatDrop(
                    offset: CGPoint(x: s.x0 + s.dx * p, y: s.y0 + s.dy * pow(p, 1.55)),
                    alpha: fadeIn * fadeOut * vis,
                    scale: s.sc
                ))
            }
        }
        return drops
    }

    var bubbleState: (alpha: CGFloat, scale: CGFloat) {
        let popStart = tRep1LiftEnd + Self.bubblePopDelayAfterRep1Lift
        let fadeStart = tRep2LowerEnd - Self.bubbleFadeLeadBeforeRep2LowerEnd
        let fadeEnd = tRep2End + Self.bubbleFadeTailAfterRep2End
        guard time >= popStart && time <= fadeEnd else { return (0, 0) }
        if time < popStart + Self.bubblePopDuration {
            let p = CGFloat((time - popStart) / Self.bubblePopDuration)
            let sc: CGFloat
            if p < 0.65 {
                let u = p / 0.65
                sc = 0.45 + 0.63 * (1 - pow(1 - u, 3))
            } else {
                let u = (p - 0.65) / 0.35
                sc = 1.08 - 0.08 * (u * u * (3 - 2 * u))
            }
            return (min(1, p / 0.35), sc)
        }
        if time > fadeStart {
            let p = CGFloat((time - fadeStart) / max(0.001, fadeEnd - fadeStart))
            let a = 1 - (p * p * (3 - 2 * p))
            return (a, 0.94 + 0.06 * a)
        }
        return (1, 1)
    }

    // MARK: - Body Anchors (Zero Leg Deformation)
    var hip: CGPoint {
        let slide = smoothstep(0.14, tHopDownEnd - 0.04) - smoothstep(tWalkBackEnd + 0.04, duration - 0.08)
        let path: CGFloat = time < tTurnRightEnd ? walkDistance : walkDist - walkDistance
        let arc = 4 * (landing * (1 - landing) + jump * (1 - jump))
        let supp = isWalking ? walkSupport : 0
        // Standing legs stay strictly vertical with fixed legLength (zero bending/squashing/stretching).
        let legHeight = sqrt(max(100, Self.legLength * Self.legLength - supp * supp))
        let floorHip = Self.floorY - 7 - legHeight
        let x = rightOriginX + 342 + 42 * slide - path
        let y = 177 + (floorHip - 177) * grounded - 26 * arc
        return CGPoint(x: x, y: y)
    }

    var head: CGPoint {
        let hopLean = 7 * (smoothstep(0.14, 0.32) - smoothstep(0.32, tHopDownEnd - 0.06))
        let fly = flyState
        // Rep 2 slight upper-torso heave & breathing compensation only; hip & legs stay completely anchored.
        let breathY = -2.8 * fly.torsoCompensate + 2.2 * fly.exhale
        let rackDipY = 6.5 * rackLean
        let catchBreathBob = (time >= tPlaceRackEnd && time < tCatchBreathEnd)
            ? 2.2 * sin(CGFloat((time - tPlaceRackEnd) / Self.catchBreathDuration) * .pi * 2)
            : 0
        return CGPoint(
            x: hip.x + facing * (-13 * seated + hopLean),
            y: hip.y - 98 + breathY + rackDipY + catchBreathBob
        )
    }

    var mouth: CGPoint {
        CGPoint(x: head.x + facing * 47, y: head.y - 3 + max(0, front) * 10)
    }

    // MARK: - Rigid Fixed-Length Limbs
    struct Limb {
        let root: CGPoint
        let angle: CGFloat
        let length: CGFloat
        let reflected: Bool
        let zDepth: CGFloat
        var tip: CGPoint {
            CGPoint(x: root.x + length * cos(angle), y: root.y + length * sin(angle))
        }
    }

    func leg(side: CGFloat) -> Limb {
        let n = CGFloat(fullStrides)
        let index = min(n, floor(walkStep))
        let phase = walkStep - index
        let swing = isWalking && ((index.truncatingRemainder(dividingBy: 2) == 0) == (side < 0))
        let start = max(0, index - 1)
        let end = min(n, index + 1)
        let swingX = (start + (end - start) * phase * phase * (3 - 2 * phase)) * strideLen - walkDistance
        let dx: CGFloat = isWalking ? facing * (swing ? swingX : walkSupport) : 0
        let footLift = swing ? 16 * pow(sin(phase * .pi), 2) : 0

        let screenSide = side * front
        let sideView = abs(facing)
        let standRootX = hip.x + side * 3 * sideView + 21 * screenSide
        let rootX = standRootX * (1 - seated) + (hip.x + (side < 0 ? 14 : 21)) * seated
        let rootY = hip.y - footLift - (side > 0 ? 9 * seated : 0)

        let seatAngle: CGFloat = side < 0 ? atan2(15.0, 61.0) : 0.15
        let clampedDx = max(-Self.legLength * 0.88, min(Self.legLength * 0.88, dx))
        let walkAngle = acos(clampedDx / Self.legLength)
        return Limb(root: CGPoint(x: rootX, y: rootY),
                    angle: walkAngle + (seatAngle - walkAngle) * seated,
                    length: Self.legLength,
                    reflected: side > 0,
                    zDepth: -side * facing)
    }

    func arm(side: CGFloat) -> Limb {
        let sideView = abs(facing)
        let walking = isWalking ? min(1, walkStep, totalSteps - walkStep) : 0
        let swing = side * facing * 0.38 * cos(walkStep * .pi) * walking
        let screenXSign = side * front
        let zDepth = -side * facing

        let walkRestAngle = CGFloat.pi / 2 - 0.16 * facing + swing
        let seatedAngle: CGFloat = side < 0 ? atan2(28.0, 61.0) : 0.65
        let baseAngle = walkRestAngle + seated * (seatedAngle - walkRestAngle)
        let tuck = side > 0 ? 37 * seated : 0
        let baseRoot = CGPoint(
            x: hip.x + side * 24 * sideView + 45 * screenXSign - tuck,
            y: hip.y - 60
        )

        let inWorkout = time >= tTurnToRackEnd && time <= tCatchBreathEnd
        guard inWorkout else {
            return Limb(root: baseRoot, angle: baseAngle, length: Self.armLength,
                        reflected: side > 0, zDepth: zDepth)
        }

        let fly = flyState
        let abd = fly.abduction + fly.tremorAngle
        let flyAngle = CGFloat.pi / 2 - screenXSign * abd
        // Subtle natural shoulder movement (<= 4px, avoiding exaggerated shrugging) + loaded peak tremor
        let shoulderLift = -2.4 * fly.liftFactor - 1.4 * fly.torsoCompensate + fly.tremorY
        let flyRoot = CGPoint(
            x: hip.x + side * 20 * sideView + 45 * screenXSign,
            y: hip.y - 60 + shoulderLift
        )

        // Reaching forward toward both dumbbells while facing the rack (back view: side +1 is left, side -1 is right)
        let targetRackGrip = side > 0 ? Self.leftRackGrip : Self.rightRackGrip
        let liftY = targetRackGrip.y - 16 * liftOffArc
        let rackShoulderY = hip.y - 58 + 5 * rackLean
        let dy = liftY - rackShoulderY
        let dx = sqrt(max(0, Self.armLength * Self.armLength - dy * dy))
        let rackRootX = side > 0 ? (targetRackGrip.x + dx) : (targetRackGrip.x - dx)
        let rackRoot = CGPoint(x: rackRootX, y: rackShoulderY)
        let rackAngle: CGFloat = side > 0
            ? (CGFloat.pi - asin(max(-1, min(1, dy / Self.armLength))))
            : asin(max(-1, min(1, dy / Self.armLength)))

        let finalRoot = flyRoot.toward(rackRoot, rackReach)
        let finalAngle = flyAngle + rackReach * (rackAngle - flyAngle)

        // Keeping reflected = (side > 0) matches natural lateral-raise biomechanics:
        // in front view both elbows arch outward/upward like wings (飞鸟) with zero mid-turn flip.
        return Limb(root: finalRoot, angle: finalAngle, length: Self.armLength,
                    reflected: side > 0, zDepth: zDepth)
    }

    func dumbbellTransform(side: CGFloat) -> (center: CGPoint, angle: CGFloat) {
        let a = arm(side: side)
        let tip = a.tip
        let fly = flyState
        let screenXSign = side * front
        // Smooth wrist orientation from natural rest along outer thighs (32°) to neutral-pitched shoulder level (74°)
        let tiltMag = Self.restDumbbellTilt + (Self.peakDumbbellTilt - Self.restDumbbellTilt) * fly.liftFactor + fly.tremorAngle * 0.85
        let flyDbAngle = -screenXSign * tiltMag
        return (tip, flyDbAngle * (1 - rackReach))
    }
}
