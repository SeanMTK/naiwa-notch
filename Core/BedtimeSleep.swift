import Foundation

// Unified full-room top-down coordinates (left: 0..<786, walkway: 786..<786+gapUnits, right: 786+gapUnits..<1516+gapUnits).
// Strict rigid-limb kinematics: both legs and arms keep exact original sprite lengths with zero stretching or squashing.
// Simplified, fluid 3-stage supine (face-up, belly-up) bedtime animation directly on top of the original bed:
//   - .goToBed:        hop off chair -> sleepy walk -> sit on bed edge (brief yawn) -> smoothly recline face-up onto pillow
//   - .sleepLoop:      infinite supine sleep facing ceiling; round belly gently rises/falls with breathing + floating zzz
//   - .wakeUpToChair:  either natural groggy wake (rub eye + stretch) or clicked disturbed wake (turn & side-glance at user -> reluctant sit up & return)
struct BedtimeSleep {
    enum Stage: Equatable {
        case goToBed
        case sleepLoop
        case wakeUpToChair
    }

    // MARK: - Tunable Part A Timing Constants (goToBed, ~7.1s at 60fps)
    static let hopDownDuration: TimeInterval = 0.68
    static let turnLeftDuration: TimeInterval = 0.36
    static let sleepyWalkStepDuration: TimeInterval = 0.175
    static let hopOntoBedDuration: TimeInterval = 0.90
    static let sitPauseDuration: TimeInterval = 0.52
    static let lieBackDuration: TimeInterval = 1.40

    // MARK: - Tunable Part B Sleep Loop & Zzz Constants (infinite in app; ~4.2s in fullDemo)
    static let demoSleepHoldDuration: TimeInterval = 4.20
    static let breathPeriod: TimeInterval = 3.00
    static let bellyBaseBulgePx: CGFloat = 2.0
    static let bellyBreathBulgePx: CGFloat = 5.0
    static let zzzLifetime: TimeInterval = 2.60
    static let zzzSpawnSpacing: TimeInterval = 0.85
    static let zzzRisePx: CGFloat = 68.0
    static let zzzDriftXPx: CGFloat = 20.0
    static let zzzSwayAmplitudePx: CGFloat = 7.5
    static let zzzMaxTiltRad: CGFloat = 0.16
    static let zzzSizes: [CGFloat] = [18, 24, 31]

    // MARK: - Tunable Part C Timing Constants (wakeUpToChair)
    static let wakeGroggyDuration: TimeInterval = 1.32
    static let disturbedGlanceDuration: TimeInterval = 1.32
    static let sitUpDuration: TimeInterval = 1.04
    static let stretchDuration: TimeInterval = 0.68
    static let disturbedPauseDuration: TimeInterval = 0.24
    static let hopOffBedDuration: TimeInterval = 0.66
    static let turnRightDuration: TimeInterval = 0.24
    static let briskWalkStepDuration: TimeInterval = 0.145
    static let hopUpChairDuration: TimeInterval = 0.64

    // MARK: - Tunable Supine Posture Constants
    // Rotating side-profile right (turn = 0, facing = +1) by -86° rests the back flat on the bed,
    // puts the head on the left pillow facing straight UP at the ceiling, and shows the round belly from the side.
    static let lyingBodyAngle: CGFloat = -86 * .pi / 180
    static let stretchAbductionAngle: CGFloat = 132 * .pi / 180

    // MARK: - Room & Character Anchors (locked to original sprite proportions)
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

    // Bed positioning directly atop the original static bed artwork
    static let bedStandX: CGFloat = 308
    static let bedSitHip = CGPoint(x: 282, y: 162)
    static let bedLieHip = CGPoint(x: 278, y: 122)

    let stage: Stage
    let time: TimeInterval
    let sleepClock: TimeInterval
    let wakeStartSleepClock: TimeInterval?
    let disturbedWake: Bool
    let gapUnits: CGFloat

    init(
        stage: Stage,
        time: TimeInterval,
        sleepClock: TimeInterval = 0,
        wakeStartSleepClock: TimeInterval? = nil,
        disturbedWake: Bool = false,
        gapUnits: CGFloat = 146
    ) {
        self.stage = stage
        self.time = max(0, time)
        self.sleepClock = max(0, sleepClock)
        self.wakeStartSleepClock = wakeStartSleepClock
        self.disturbedWake = disturbedWake
        self.gapUnits = gapUnits
    }

    // Convenience constructor for chained full demo (Part A -> Part B hold -> Part C)
    static func fullDemo(at totalTime: TimeInterval, disturbedWake: Bool = false, gapUnits: CGFloat = 146) -> BedtimeSleep {
        let probe = BedtimeSleep(stage: .goToBed, time: 0, disturbedWake: disturbedWake, gapUnits: gapUnits)
        let partA = probe.goToBedDuration
        let partB = Self.demoSleepHoldDuration
        let clamped = max(0, totalTime)
        if clamped < partA {
            return BedtimeSleep(stage: .goToBed, time: clamped, sleepClock: 0, gapUnits: gapUnits)
        } else if clamped < partA + partB {
            let st = clamped - partA
            return BedtimeSleep(stage: .sleepLoop, time: st, sleepClock: st, gapUnits: gapUnits)
        } else {
            let wt = clamped - partA - partB
            return BedtimeSleep(
                stage: .wakeUpToChair,
                time: wt,
                sleepClock: partB + wt,
                wakeStartSleepClock: partB,
                disturbedWake: disturbedWake,
                gapUnits: gapUnits
            )
        }
    }

    var rightOriginX: CGFloat { Self.leftWidth + gapUnits }
    var fullRoomWidth: CGFloat { Self.leftWidth + gapUnits + Self.rightWidth }
    var chairLandX: CGFloat { rightOriginX + 384 }
    var walkDist: CGFloat { max(80, chairLandX - Self.bedStandX) }
    var fullStrides: Int { max(11, Int((walkDist / 56).rounded())) }
    var strideLen: CGFloat { walkDist / CGFloat(fullStrides) }
    var totalSteps: CGFloat { CGFloat(fullStrides + 1) }

    var sleepyWalkDuration: TimeInterval { TimeInterval(fullStrides + 1) * Self.sleepyWalkStepDuration }
    var briskWalkDuration: TimeInterval { TimeInterval(fullStrides + 1) * Self.briskWalkStepDuration }

    // MARK: - Part A Milestones (goToBed)
    var tA_HopDownEnd: TimeInterval { Self.hopDownDuration }
    var tA_TurnLeftEnd: TimeInterval { tA_HopDownEnd + Self.turnLeftDuration }
    var tA_WalkEnd: TimeInterval { tA_TurnLeftEnd + sleepyWalkDuration }
    var tA_HopBedEnd: TimeInterval { tA_WalkEnd + Self.hopOntoBedDuration }
    var tA_SitPauseEnd: TimeInterval { tA_HopBedEnd + Self.sitPauseDuration }
    var goToBedDuration: TimeInterval { tA_SitPauseEnd + Self.lieBackDuration }

    // MARK: - Part C Milestones (wakeUpToChair)
    var tC_WakeEnd: TimeInterval { disturbedWake ? Self.disturbedGlanceDuration : Self.wakeGroggyDuration }
    var tC_SitUpEnd: TimeInterval { tC_WakeEnd + Self.sitUpDuration }
    var tC_StretchEnd: TimeInterval { tC_SitUpEnd + (disturbedWake ? Self.disturbedPauseDuration : Self.stretchDuration) }
    var tC_HopOffEnd: TimeInterval { tC_StretchEnd + Self.hopOffBedDuration }
    var tC_TurnRightEnd: TimeInterval { tC_HopOffEnd + Self.turnRightDuration }
    var tC_WalkBackEnd: TimeInterval { tC_TurnRightEnd + briskWalkDuration }
    var wakeUpDuration: TimeInterval { tC_WalkBackEnd + Self.hopUpChairDuration }

    var fullDemoDuration: TimeInterval { goToBedDuration + Self.demoSleepHoldDuration + wakeUpDuration }

    var isStageComplete: Bool {
        switch stage {
        case .goToBed: return time >= goToBedDuration
        case .sleepLoop: return false
        case .wakeUpToChair: return time >= wakeUpDuration
        }
    }

    private func smooth(_ t: TimeInterval, _ start: TimeInterval, _ end: TimeInterval) -> CGFloat {
        let x = min(1, max(0, (t - start) / max(0.0001, end - start)))
        return x * x * (3 - 2 * x)
    }

    // MARK: - Posture & Breathing State

    var active: CGFloat {
        switch stage {
        case .goToBed: return smooth(time, 0.04, 0.18)
        case .sleepLoop: return 1
        case .wakeUpToChair: return 1 - smooth(time, wakeUpDuration - 0.18, wakeUpDuration - 0.04)
        }
    }

    var seatedOnChair: CGFloat {
        switch stage {
        case .goToBed: return 1 - smooth(time, 0.18, tA_HopDownEnd - 0.04)
        case .sleepLoop: return 0
        case .wakeUpToChair: return smooth(time, tC_WalkBackEnd + 0.04, wakeUpDuration - 0.10)
        }
    }

    var onBed: CGFloat {
        switch stage {
        case .goToBed: return smooth(time, tA_WalkEnd + 0.10, tA_HopBedEnd - 0.22)
        case .sleepLoop: return 1
        case .wakeUpToChair: return 1 - smooth(time, tC_StretchEnd + 0.08, tC_HopOffEnd - 0.12)
        }
    }

    // Gravity-assisted smooth recline onto the pillow, and steady sit-up when waking
    var lyingFactor: CGFloat {
        switch stage {
        case .goToBed:
            if time < tA_SitPauseEnd { return 0 }
            let p = CGFloat(min(1, max(0, (time - tA_SitPauseEnd) / (Self.lieBackDuration - 0.26))))
            return p < 0.52
                ? 0.52 * pow(p / 0.52, 1.50)
                : 0.52 + 0.48 * (1 - pow(1 - (p - 0.52) / 0.48, 2.5))
        case .sleepLoop:
            return 1
        case .wakeUpToChair:
            if disturbedWake {
                // Slightly prop head up (~16%) while glaring sideways at the user who woke it up!
                let prop = 0.16 * smooth(time, 0.10, 0.34)
                if time < tC_WakeEnd { return 1 - prop }
                let p = CGFloat(min(1, max(0, (time - tC_WakeEnd) / Self.sitUpDuration)))
                return (1 - prop) * (1 - (p * p * (3 - 2 * p)))
            }
            if time < tC_WakeEnd { return 1 }
            let p = CGFloat(min(1, max(0, (time - tC_WakeEnd) / Self.sitUpDuration)))
            return 1 - (p * p * (3 - 2 * p))
        }
    }

    var grounded: CGFloat {
        switch stage {
        case .goToBed:
            return smooth(time, 0.22, tA_HopDownEnd) - smooth(time, tA_WalkEnd + 0.05, tA_WalkEnd + 0.42)
        case .sleepLoop:
            return 0
        case .wakeUpToChair:
            return smooth(time, tC_StretchEnd + 0.22, tC_HopOffEnd) - smooth(time, tC_WalkBackEnd + 0.02, wakeUpDuration - 0.08)
        }
    }

    var sleepBreath: CGFloat {
        switch stage {
        case .goToBed:
            return smooth(time, goToBedDuration - 0.36, goToBedDuration) * 0.12
        case .sleepLoop:
            let fadeIn = min(CGFloat(1), CGFloat(time / 0.60))
            return fadeIn * (0.5 - 0.5 * cos(CGFloat(sleepClock / Self.breathPeriod) * CGFloat.pi * 2))
        case .wakeUpToChair:
            let dampDur = disturbedWake ? 0.25 : 0.70
            let damp = 1 - smooth(time, 0, dampDur)
            guard damp > 0.001 else { return 0 }
            return damp * (0.5 - 0.5 * cos(CGFloat(sleepClock / Self.breathPeriod) * CGFloat.pi * 2))
        }
    }

    // Modest, natural belly fullness + gentle rhythmic breathing expansion visible from the side
    var bellyBulgePx: CGFloat {
        lyingFactor * (Self.bellyBaseBulgePx + Self.bellyBreathBulgePx * sleepBreath)
    }

    var bodyAngle: CGFloat {
        let base = Self.lyingBodyAngle * lyingFactor
        if stage == .goToBed {
            let settleStart = goToBedDuration - 0.34
            if time >= settleStart && time < goToBedDuration {
                let u = CGFloat((time - settleStart) / 0.34)
                return base + sin(u * CGFloat.pi * 2) * sin(u * CGFloat.pi) * 0.035
            }
        }
        if stage == .wakeUpToChair && disturbedWake && time < 0.22 {
            // Subtle startled jolt when clicked mid-sleep
            let u = CGFloat(time / 0.22)
            return base + 0.045 * sin(u * CGFloat.pi)
        }
        return base
    }

    var mattressBounce: CGFloat {
        switch stage {
        case .goToBed:
            let landT = tA_HopBedEnd - 0.28
            if time >= landT && time < landT + 0.34 {
                let p = CGFloat((time - landT) / 0.34)
                return 6.0 * sin(p * CGFloat.pi * 1.5) * exp(-p * 3.0)
            }
            let lieLandT = goToBedDuration - 0.34
            if time >= lieLandT && time < goToBedDuration {
                let p = CGFloat((time - lieLandT) / 0.34)
                return 3.5 * sin(p * CGFloat.pi) * exp(-p * 2.2)
            }
            return 0
        case .sleepLoop:
            return 0
        case .wakeUpToChair:
            let offT = tC_StretchEnd + 0.14
            if time >= offT && time < offT + 0.30 {
                let p = CGFloat((time - offT) / 0.30)
                return -3.2 * sin(p * CGFloat.pi) * exp(-p * 2.5)
            }
            return 0
        }
    }

    // Turntable yaw: 0 = side-profile right (face-up & belly-up when rotated -86°), pi/2 = facing user, pi = left
    var turn: CGFloat {
        switch stage {
        case .goToBed:
            let toLeft = CGFloat.pi * smooth(time, tA_HopDownEnd, tA_TurnLeftEnd)
            let sitFront = -0.50 * CGFloat.pi * smooth(time, tA_WalkEnd, tA_HopBedEnd - 0.12)
            let turnSupine = -0.50 * CGFloat.pi * smooth(time, tA_SitPauseEnd, tA_SitPauseEnd + Self.lieBackDuration * 0.65)
            return toLeft + sitFront + turnSupine
        case .sleepLoop:
            return 0
        case .wakeUpToChair:
            if disturbedWake {
                // Immediately turn face toward the user on the pillow to deliver the side-eye glance ("瞥一眼用户")!
                let toFront = 0.50 * CGFloat.pi * smooth(time, 0.08, 0.36)
                let toRight = -0.50 * CGFloat.pi * smooth(time, tC_StretchEnd + 0.05, tC_TurnRightEnd)
                return toFront + toRight
            }
            let toFront = 0.50 * CGFloat.pi * smooth(time, tC_WakeEnd + 0.12, tC_SitUpEnd - 0.08)
            let toRight = -0.50 * CGFloat.pi * smooth(time, tC_StretchEnd + 0.05, tC_TurnRightEnd)
            return toFront + toRight
        }
    }

    var facing: CGFloat { cos(turn) }
    var front: CGFloat { sin(turn) }

    // MARK: - Rigid Walking Stride

    private var isWalking: Bool {
        switch stage {
        case .goToBed: return time >= tA_TurnLeftEnd && time < tA_WalkEnd
        case .sleepLoop: return false
        case .wakeUpToChair: return time >= tC_TurnRightEnd && time < tC_WalkBackEnd
        }
    }

    private var walkStep: CGFloat {
        switch stage {
        case .goToBed:
            if time < tA_TurnLeftEnd { return 0 }
            return min(totalSteps, max(0, CGFloat((time - tA_TurnLeftEnd) / Self.sleepyWalkStepDuration)))
        case .sleepLoop:
            return totalSteps
        case .wakeUpToChair:
            if time < tC_TurnRightEnd { return 0 }
            return min(totalSteps, max(0, CGFloat((time - tC_TurnRightEnd) / Self.briskWalkStepDuration)))
        }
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

    var hip: CGPoint {
        let supp = isWalking ? walkSupport : 0
        let legHeight = sqrt(max(100, Self.legLength * Self.legLength - supp * supp))
        let floorHipY = Self.floorY - 7 - legHeight
        let bedTarget = Self.bedSitHip.toward(Self.bedLieHip, lyingFactor)

        switch stage {
        case .goToBed:
            let slide = smooth(time, 0.14, tA_HopDownEnd - 0.04)
            let land = smooth(time, 0.20, tA_HopDownEnd)
            let chairArc = 4 * land * (1 - land)
            let bedHop = smooth(time, tA_WalkEnd + 0.06, tA_HopBedEnd - 0.24)
            let bedArc = 4 * bedHop * (1 - bedHop)

            let floorX = rightOriginX + 342 + 42 * slide - walkDistance
            let x = floorX + (bedTarget.x - floorX) * bedHop
            let baseY = 177 + (floorHipY - 177) * land - 26 * chairArc
            let y = baseY + (bedTarget.y - baseY) * bedHop - 34 * bedArc + mattressBounce
            return CGPoint(x: x, y: y)

        case .sleepLoop:
            return Self.bedLieHip

        case .wakeUpToChair:
            let offHop = smooth(time, tC_StretchEnd + 0.08, tC_HopOffEnd - 0.06)
            let offArc = 4 * offHop * (1 - offHop)
            let jump = smooth(time, tC_WalkBackEnd + 0.02, wakeUpDuration - 0.08)
            let jumpArc = 4 * jump * (1 - jump)
            let chairSlide = 1 - smooth(time, tC_WalkBackEnd + 0.04, wakeUpDuration - 0.08)

            let x: CGFloat
            if time < tC_TurnRightEnd {
                x = bedTarget.x + (Self.bedStandX - bedTarget.x) * offHop
            } else if time < tC_WalkBackEnd {
                x = Self.bedStandX + walkDistance
            } else {
                x = rightOriginX + 342 + 42 * chairSlide
            }
            let bedToFloorY = bedTarget.y + (floorHipY - bedTarget.y) * offHop - 26 * offArc + mattressBounce
            let y = bedToFloorY + (177 - bedToFloorY) * jump - 26 * jumpArc
            return CGPoint(x: x, y: y)
        }
    }

    var uprightHead: CGPoint {
        let hopLean: CGFloat = stage == .goToBed
            ? 7 * (smooth(time, 0.14, 0.34) - smooth(time, 0.34, tA_HopDownEnd - 0.06))
            : 0
        return CGPoint(
            x: hip.x + facing * (-13 * seatedOnChair + hopLean),
            y: hip.y - 98
        )
    }

    var worldHead: CGPoint {
        uprightHead.rotated(around: hip, by: bodyAngle)
    }

    // MARK: - Facial Expression & Floating Zzz Particles

    struct FaceState {
        let eyesClosed: CGFloat // 0 = alert, 0.42 = sleepy/deadpan lid, 1.0 = peaceful closed arc
        let yawn: CGFloat       // 0...1 small sleepy yawn on bed edge
        let blush: CGFloat      // 0...1 soft rosy cheek blush
        let smile: CGFloat      // 0...1 refreshed wake-up smile
        let sideGlance: CGFloat // 0...1 deadpan side-eye glance at the user when woken early!
    }

    var faceState: FaceState {
        switch stage {
        case .goToBed:
            let drowsy = 0.42 * smooth(time, 0.40, 1.40)
            let closing = smooth(time, tA_SitPauseEnd + 0.45, goToBedDuration - 0.18)
            let yStart = tA_HopBedEnd - 0.20
            let yEnd = tA_SitPauseEnd + 0.06
            let yawn: CGFloat = (time >= yStart && time <= yEnd)
                ? sin(CGFloat((time - yStart) / max(0.01, yEnd - yStart)) * CGFloat.pi) : 0
            let blush = 0.44 * smooth(time, tA_SitPauseEnd + 0.55, goToBedDuration)
            return FaceState(eyesClosed: max(drowsy, closing), yawn: yawn, blush: blush, smile: 0, sideGlance: 0)

        case .sleepLoop:
            return FaceState(eyesClosed: 1.0, yawn: 0, blush: 0.46, smile: 0, sideGlance: 0)

        case .wakeUpToChair:
            if disturbedWake {
                // Snap awake into deadpan half-lidded side-eye glare at user ("瞥一眼用户"), then reluctantly get up!
                let snapOpen = smooth(time, 0.02, 0.16)
                let glanceHold = smooth(time, 0.14, 0.34) - smooth(time, tC_WakeEnd - 0.12, tC_SitUpEnd - 0.18)
                let deadpanLid = 0.44 * smooth(time, 0.12, 0.28) * (1 - smooth(time, tC_SitUpEnd, tC_HopOffEnd))
                let closed = (1 - snapOpen) + snapOpen * deadpanLid
                let blush = 0.46 * (1 - smooth(time, 0.05, 0.25))
                return FaceState(
                    eyesClosed: min(1, closed),
                    yawn: 0,
                    blush: blush,
                    smile: 0,
                    sideGlance: max(0, min(1, glanceHold))
                )
            }
            let openToGroggy = smooth(time, 0.06, 0.40)
            let clearUp = smooth(time, 0.92, 1.32)
            let baseClosed = (1 - 0.48 * openToGroggy) * (1 - clearUp)
            var blink: CGFloat = 0
            for (bs, be) in [(0.44, 0.58), (0.78, 0.90)] {
                if time >= bs && time <= be {
                    blink = max(blink, sin(CGFloat((time - bs) / (be - bs)) * CGFloat.pi))
                }
            }
            let stretchSmile = smooth(time, tC_SitUpEnd, tC_SitUpEnd + 0.20)
                - 0.50 * smooth(time, tC_StretchEnd, tC_HopOffEnd)
            let blush = 0.46 * (1 - smooth(time, 0.40, 1.50))
            return FaceState(
                eyesClosed: min(1, max(baseClosed, blink * 0.90)),
                yawn: 0,
                blush: blush,
                smile: max(0, stretchSmile),
                sideGlance: 0
            )
        }
    }

    struct ZzzGlyph {
        let pos: CGPoint
        let size: CGFloat
        let alpha: CGFloat
        let rotation: CGFloat
        let uppercase: Bool
    }

    var zzzGlyphs: [ZzzGlyph] {
        guard stage != .goToBed else { return [] }
        let life = Self.zzzLifetime
        let spacing = Self.zzzSpawnSpacing
        let origin = CGPoint(x: worldHead.x - 4, y: worldHead.y - 46)
        let maxIdx = Int(floor(sleepClock / spacing))
        var out: [ZzzGlyph] = []
        for i in max(0, maxIdx - 3)...max(0, maxIdx) {
            let spawnT = TimeInterval(i) * spacing
            if let stopT = wakeStartSleepClock, spawnT >= stopT { continue }
            let age = sleepClock - spawnT
            guard age >= 0 && age <= life else { continue }
            let p = CGFloat(age / life)
            let fadeIn = min(CGFloat(1), p / 0.18)
            let fadeOut = min(CGFloat(1), (1 - p) / 0.30)
            let x = origin.x + Self.zzzDriftXPx * p + Self.zzzSwayAmplitudePx * sin(p * CGFloat.pi * 2 + CGFloat(i))
            let y = origin.y - Self.zzzRisePx * p
            let baseSize = Self.zzzSizes[i % Self.zzzSizes.count]
            let size = baseSize * (0.58 + 0.58 * p)
            let rotation = Self.zzzMaxTiltRad * sin(p * CGFloat.pi * 2 + CGFloat(i) * 1.2)
            out.append(ZzzGlyph(
                pos: CGPoint(x: x, y: y),
                size: size,
                alpha: fadeIn * fadeOut,
                rotation: rotation,
                uppercase: (i % 3 == 2)
            ))
        }
        return out
    }

    // MARK: - Rigid Arms & Legs (zero stretching or soft deformation)

    struct Limb {
        let root: CGPoint
        let angle: CGFloat
        let reflected: Bool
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
        let footLift = swing ? 16 * pow(sin(phase * CGFloat.pi), 2) : 0

        let sideView = abs(facing)
        let standRootX = hip.x + side * (3 * sideView + 21 * front)
        let supineHipBackShift = -24 * lyingFactor * max(0, facing)
        let localRootX = standRootX * (1 - seatedOnChair) + (hip.x + (side < 0 ? 14 : 21)) * seatedOnChair + supineHipBackShift
        let localRootY = hip.y - footLift - (side > 0 ? 9 * seatedOnChair : 0) + (side > 0 ? 5 * lyingFactor : 0)

        let seatAngle: CGFloat = side < 0 ? atan2(15.0, 61.0) : 0.15
        let clampedDx = max(-Self.legLength * 0.88, min(Self.legLength * 0.88, dx))
        let walkAngle = acos(clampedDx / Self.legLength)
        let bedSitAngle: CGFloat = CGFloat.pi / 2 - 0.10 * side
        let bedLieAngle: CGFloat = CGFloat.pi / 2 + (side > 0 ? 0.22 : 0.14)
        let bedLegAngle = bedSitAngle + (bedLieAngle - bedSitAngle) * lyingFactor
        let uprightAngle = (walkAngle + (bedLegAngle - walkAngle) * onBed) * (1 - seatedOnChair) + seatAngle * seatedOnChair

        let rotatedRoot = CGPoint(x: localRootX, y: localRootY).rotated(around: hip, by: bodyAngle)
        return Limb(root: rotatedRoot, angle: uprightAngle + bodyAngle, reflected: side > 0)
    }

    private var eyeRubWeight: CGFloat {
        guard stage == .wakeUpToChair && !disturbedWake else { return 0 }
        return smooth(time, 0.28, 0.46) - smooth(time, 0.84, 1.06)
    }

    private var stretchWeight: CGFloat {
        guard stage == .wakeUpToChair && !disturbedWake else { return 0 }
        return smooth(time, tC_SitUpEnd + 0.04, tC_SitUpEnd + 0.22) - smooth(time, tC_StretchEnd - 0.20, tC_StretchEnd)
    }

    func arm(side: CGFloat) -> Limb {
        let sideView = abs(facing)
        let walking = isWalking ? min(1, walkStep, totalSteps - walkStep) : 0
        let swing = side * facing * 0.38 * cos(walkStep * CGFloat.pi) * walking
        let restAngle = CGFloat.pi / 2 - 0.16 * facing + swing
        let seatedAngle: CGFloat = side < 0 ? atan2(28.0, 61.0) : 0.65
        var localAngle = restAngle + seatedOnChair * (seatedAngle - restAngle)

        if onBed > 0 {
            let bedSitAngle = CGFloat.pi / 2 - side * 0.18
            // Near arm (side < 0 when facing right) rests cozily on the gently breathing belly
            let bedLieAngle: CGFloat = side < 0
                ? (0.98 - 0.10 * sleepBreath)
                : (CGFloat.pi / 2 + 0.16)
            let bedAngle = bedSitAngle + (bedLieAngle - bedSitAngle) * lyingFactor
            localAngle = localAngle + onBed * (bedAngle - localAngle)
        }

        if stretchWeight > 0 {
            let stretchTarget = CGFloat.pi / 2 - side * Self.stretchAbductionAngle
            localAngle = localAngle + stretchWeight * (stretchTarget - localAngle)
        }

        let tuck = side > 0 ? 37 * seatedOnChair : 0
        let supineShShiftX: CGFloat = (side < 0 ? 8 : -16) * lyingFactor * max(0, facing)
        let localRoot = CGPoint(
            x: hip.x + side * (24 * sideView + 45 * front) - tuck + supineShShiftX,
            y: hip.y - 60 + (side < 0 ? 6 * lyingFactor : 0)
        )
        var rotatedRoot = localRoot.rotated(around: hip, by: bodyAngle)
        var worldAngle = localAngle + bodyAngle

        // Natural wake: near arm lifts from belly to gently rub cheek/eye
        if side < 0 && eyeRubWeight > 0.001 {
            let rubW = eyeRubWeight
            let rubTarget = CGPoint(
                x: worldHead.x + 14 + 4.5 * cos(CGFloat(time) * 14.0),
                y: worldHead.y - 14 + 4.5 * sin(CGFloat(time) * 14.0)
            )
            let rubSh = rotatedRoot.toward(CGPoint(x: worldHead.x + 50, y: worldHead.y + 10), 0.35)
            let rubAngle = atan2(rubTarget.y - rubSh.y, rubTarget.x - rubSh.x)
            rotatedRoot = rotatedRoot.toward(rubSh, rubW)
            worldAngle = worldAngle + rubW * (rubAngle - worldAngle)
            return Limb(root: rotatedRoot, angle: worldAngle, reflected: rubW > 0.45)
        }

        return Limb(root: rotatedRoot, angle: worldAngle, reflected: side > 0)
    }
}

extension CGPoint {
    func rotated(around pivot: CGPoint, by angle: CGFloat) -> CGPoint {
        let dx = x - pivot.x
        let dy = y - pivot.y
        let c = cos(angle)
        let s = sin(angle)
        return CGPoint(x: pivot.x + dx * c - dy * s, y: pivot.y + dx * s + dy * c)
    }
}
