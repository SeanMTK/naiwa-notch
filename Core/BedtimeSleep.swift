import Foundation

// Unified full-room top-down coordinates (left: 0..<786, walkway: 786..<786+gapUnits, right: 786+gapUnits..<1516+gapUnits).
// Strict rigid-limb kinematics: both legs and arms keep exact original sprite lengths with zero stretching or squashing.
// Three composable stages:
//   - .goToBed:        hop off chair -> sleepy walk -> peel blanket -> sit & yawn -> lie onto pillow -> pull blanket up
//   - .sleepLoop:      infinite rhythmic breathing + floating zzz particles (can wait indefinitely for external wake trigger)
//   - .wakeUpToChair:  stop zzz -> groggy eye-rub -> push blanket open -> sit up & stretch -> hop off -> smooth blanket flat -> brisk walk -> hop onto chair
struct BedtimeSleep {
    enum Stage: Equatable {
        case goToBed
        case sleepLoop
        case wakeUpToChair
    }

    // MARK: - Tunable Part A Timing Constants (goToBed, ~9.2s at 60fps)
    static let hopDownDuration: TimeInterval = 0.76
    static let turnLeftDuration: TimeInterval = 0.40
    static let sleepyWalkStepDuration: TimeInterval = 0.185
    static let faceBedDuration: TimeInterval = 0.28
    static let peelBlanketDuration: TimeInterval = 1.15
    static let hopOntoBedDuration: TimeInterval = 0.92
    static let lieDownDuration: TimeInterval = 1.25
    static let pullBlanketUpDuration: TimeInterval = 1.00

    // MARK: - Tunable Part B Sleep Loop & Zzz Constants (infinite in app; ~3.8s in fullDemo)
    static let demoSleepHoldDuration: TimeInterval = 3.80
    static let breathPeriod: TimeInterval = 3.00
    static let breathLiftPx: CGFloat = 4.2
    static let zzzLifetime: TimeInterval = 2.60
    static let zzzSpawnSpacing: TimeInterval = 0.85
    static let zzzRisePx: CGFloat = 68.0
    static let zzzDriftXPx: CGFloat = 22.0
    static let zzzSwayAmplitudePx: CGFloat = 8.0
    static let zzzMaxTiltRad: CGFloat = 0.16
    static let zzzSizes: [CGFloat] = [18, 24, 31]

    // MARK: - Tunable Part C Timing Constants (wakeUpToChair, ~9.5s at 60fps)
    static let wakeGroggyDuration: TimeInterval = 1.48
    static let pushBlanketOpenDuration: TimeInterval = 0.88
    static let sitUpDuration: TimeInterval = 1.15
    static let stretchDuration: TimeInterval = 0.72
    static let hopOffBedDuration: TimeInterval = 0.68
    static let smoothBlanketDuration: TimeInterval = 0.92
    static let turnRightDuration: TimeInterval = 0.34
    static let briskWalkStepDuration: TimeInterval = 0.145
    static let hopUpChairDuration: TimeInterval = 0.68

    // MARK: - Tunable Posture & Blanket Geometry Constants
    static let lyingBodyAngle: CGFloat = -81 * .pi / 180
    static let stretchAbductionAngle: CGFloat = 132 * .pi / 180
    static let quiltMoundMaxHeightPx: CGFloat = 58.0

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

    // Bed & blanket extraction anchors (full-room left-panel coordinates)
    static let bedPatchRect = CGRect(x: 188, y: 142, width: 294, height: 76)
    static let bedStandX: CGFloat = 286
    static let bedSitHip = CGPoint(x: 262, y: 162)
    static let bedLieHip = CGPoint(x: 268, y: 158)
    static let blanketClosedX: CGFloat = 190
    static let blanketOpenX: CGFloat = 368

    let stage: Stage
    let time: TimeInterval
    let sleepClock: TimeInterval
    let wakeStartSleepClock: TimeInterval?
    let gapUnits: CGFloat

    init(
        stage: Stage,
        time: TimeInterval,
        sleepClock: TimeInterval = 0,
        wakeStartSleepClock: TimeInterval? = nil,
        gapUnits: CGFloat = 146
    ) {
        self.stage = stage
        self.time = max(0, time)
        self.sleepClock = max(0, sleepClock)
        self.wakeStartSleepClock = wakeStartSleepClock
        self.gapUnits = gapUnits
    }

    // Convenience constructor for chained full demo (Part A -> Part B hold -> Part C)
    static func fullDemo(at totalTime: TimeInterval, gapUnits: CGFloat = 146) -> BedtimeSleep {
        let probe = BedtimeSleep(stage: .goToBed, time: 0, gapUnits: gapUnits)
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
                gapUnits: gapUnits
            )
        }
    }

    var rightOriginX: CGFloat { Self.leftWidth + gapUnits }
    var fullRoomWidth: CGFloat { Self.leftWidth + gapUnits + Self.rightWidth }
    var chairLandX: CGFloat { rightOriginX + 384 }
    var walkDist: CGFloat { max(80, chairLandX - Self.bedStandX) }
    var fullStrides: Int { max(12, Int((walkDist / 56).rounded())) }
    var strideLen: CGFloat { walkDist / CGFloat(fullStrides) }
    var totalSteps: CGFloat { CGFloat(fullStrides + 1) }

    var sleepyWalkDuration: TimeInterval { TimeInterval(fullStrides + 1) * Self.sleepyWalkStepDuration }
    var briskWalkDuration: TimeInterval { TimeInterval(fullStrides + 1) * Self.briskWalkStepDuration }

    // MARK: - Part A Milestones (goToBed)
    var tA_HopDownEnd: TimeInterval { Self.hopDownDuration }
    var tA_TurnLeftEnd: TimeInterval { tA_HopDownEnd + Self.turnLeftDuration }
    var tA_WalkEnd: TimeInterval { tA_TurnLeftEnd + sleepyWalkDuration }
    var tA_FaceBedEnd: TimeInterval { tA_WalkEnd + Self.faceBedDuration }
    var tA_PeelEnd: TimeInterval { tA_FaceBedEnd + Self.peelBlanketDuration }
    var tA_HopBedEnd: TimeInterval { tA_PeelEnd + Self.hopOntoBedDuration }
    var tA_LieEnd: TimeInterval { tA_HopBedEnd + Self.lieDownDuration }
    var goToBedDuration: TimeInterval { tA_LieEnd + Self.pullBlanketUpDuration }

    // MARK: - Part C Milestones (wakeUpToChair)
    var tC_WakeEnd: TimeInterval { Self.wakeGroggyDuration }
    var tC_PushOpenEnd: TimeInterval { tC_WakeEnd + Self.pushBlanketOpenDuration }
    var tC_SitUpEnd: TimeInterval { tC_PushOpenEnd + Self.sitUpDuration }
    var tC_StretchEnd: TimeInterval { tC_SitUpEnd + Self.stretchDuration }
    var tC_HopOffEnd: TimeInterval { tC_StretchEnd + Self.hopOffBedDuration }
    var tC_SmoothEnd: TimeInterval { tC_HopOffEnd + Self.smoothBlanketDuration }
    var tC_TurnRightEnd: TimeInterval { tC_SmoothEnd + Self.turnRightDuration }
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

    // MARK: - Layer & Posture State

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
        case .goToBed: return smooth(time, tA_PeelEnd + 0.10, tA_HopBedEnd - 0.25)
        case .sleepLoop: return 1
        case .wakeUpToChair: return 1 - smooth(time, tC_StretchEnd + 0.08, tC_HopOffEnd - 0.12)
        }
    }

    // Smooth gravity-assisted lie-down with soft pillow deceleration, and steady push-up sit-up
    var lyingFactor: CGFloat {
        switch stage {
        case .goToBed:
            if time < tA_HopBedEnd { return 0 }
            let p = CGFloat(min(1, max(0, (time - tA_HopBedEnd) / (Self.lieDownDuration - 0.30))))
            return p < 0.55
                ? 0.55 * pow(p / 0.55, 1.55)
                : 0.55 + 0.45 * (1 - pow(1 - (p - 0.55) / 0.45, 2.6))
        case .sleepLoop:
            return 1
        case .wakeUpToChair:
            if time < tC_PushOpenEnd { return 1 }
            let p = CGFloat(min(1, max(0, (time - tC_PushOpenEnd) / Self.sitUpDuration)))
            return 1 - (p * p * (3 - 2 * p))
        }
    }

    // Blanket fold progress: 0 = flat matching original artwork, 1 = peeled open toward foot of bed
    var blanketOpenProgress: CGFloat {
        switch stage {
        case .goToBed:
            let open = smooth(time, tA_FaceBedEnd + 0.14, tA_PeelEnd - 0.08)
            let close = smooth(time, tA_LieEnd + 0.14, goToBedDuration - 0.10)
            return max(0, min(1, open - close))
        case .sleepLoop:
            return 0
        case .wakeUpToChair:
            let open = smooth(time, tC_WakeEnd + 0.10, tC_PushOpenEnd - 0.06)
            let close = smooth(time, tC_HopOffEnd + 0.12, tC_SmoothEnd - 0.08)
            return max(0, min(1, open - close))
        }
    }

    // Subtle upward arc lift while hand is actively pulling or smoothing the blanket corner
    var blanketPullLift: CGFloat {
        switch stage {
        case .goToBed:
            if time >= tA_FaceBedEnd + 0.14 && time <= tA_PeelEnd - 0.08 {
                let p = CGFloat((time - (tA_FaceBedEnd + 0.14)) / max(0.01, (tA_PeelEnd - 0.08) - (tA_FaceBedEnd + 0.14)))
                return sin(p * .pi)
            }
            if time >= tA_LieEnd + 0.14 && time <= goToBedDuration - 0.10 {
                let p = CGFloat((time - (tA_LieEnd + 0.14)) / max(0.01, (goToBedDuration - 0.10) - (tA_LieEnd + 0.14)))
                return sin(p * .pi) * 0.80
            }
            return 0
        case .sleepLoop:
            return 0
        case .wakeUpToChair:
            if time >= tC_WakeEnd + 0.10 && time <= tC_PushOpenEnd - 0.06 {
                let p = CGFloat((time - (tC_WakeEnd + 0.10)) / max(0.01, (tC_PushOpenEnd - 0.06) - (tC_WakeEnd + 0.10)))
                return sin(p * .pi) * 0.80
            }
            if time >= tC_HopOffEnd + 0.12 && time <= tC_SmoothEnd - 0.08 {
                let p = CGFloat((time - (tC_HopOffEnd + 0.12)) / max(0.01, (tC_SmoothEnd - 0.08) - (tC_HopOffEnd + 0.12)))
                return sin(p * .pi)
            }
            return 0
        }
    }

    // Cozy quilt puffiness dome over the sleeping frog (0 when empty or open so flat bed matches original 1:1)
    var blanketMound: CGFloat {
        let cover = max(0, 1 - blanketOpenProgress)
        return lyingFactor * pow(cover, 1.8)
    }

    // Z-order switch: frog walks/peels/smooths in foreground; sits/lies/sleeps tucked behind foreground blanket layer
    var frogBehindBlanket: Bool {
        switch stage {
        case .goToBed: return time >= tA_PeelEnd + 0.35
        case .sleepLoop: return true
        case .wakeUpToChair: return time < tC_StretchEnd + 0.32
        }
    }

    // True whenever the bed base sheet patch + dynamic blanket need to replace the static original bed area
    var bedLayerActive: Bool {
        blanketOpenProgress > 0.002 || frogBehindBlanket || sleepBreath > 0.002 || blanketMound > 0.002
    }

    var grounded: CGFloat {
        switch stage {
        case .goToBed:
            return smooth(time, 0.22, tA_HopDownEnd) - smooth(time, tA_PeelEnd + 0.05, tA_PeelEnd + 0.45)
        case .sleepLoop:
            return 0
        case .wakeUpToChair:
            return smooth(time, tC_StretchEnd + 0.25, tC_HopOffEnd) - smooth(time, tC_WalkBackEnd + 0.02, wakeUpDuration - 0.08)
        }
    }

    var sleepBreath: CGFloat {
        switch stage {
        case .goToBed:
            return 0
        case .sleepLoop:
            let fadeIn = min(CGFloat(1), CGFloat(time / 0.55))
            return fadeIn * (0.5 - 0.5 * cos(CGFloat(sleepClock / Self.breathPeriod) * .pi * 2))
        case .wakeUpToChair:
            let damp = 1 - smooth(time, 0, 0.65)
            guard damp > 0.001 else { return 0 }
            return damp * (0.5 - 0.5 * cos(CGFloat(sleepClock / Self.breathPeriod) * .pi * 2))
        }
    }

    var bodyAngle: CGFloat {
        let base = Self.lyingBodyAngle * lyingFactor
        switch stage {
        case .goToBed:
            let nuzzle: CGFloat = (time >= tA_LieEnd - 0.34 && time < tA_LieEnd)
                ? sin(CGFloat((time - (tA_LieEnd - 0.34)) / 0.34) * .pi * 2)
                    * sin(CGFloat((time - (tA_LieEnd - 0.34)) / 0.34) * .pi) * 0.055
                : 0
            return base + nuzzle
        case .sleepLoop:
            return base + 0.015 * sleepBreath
        case .wakeUpToChair:
            return base + 0.015 * sleepBreath * lyingFactor
        }
    }

    var mattressBounce: CGFloat {
        switch stage {
        case .goToBed:
            let landT = tA_HopBedEnd - 0.32
            if time >= landT && time < landT + 0.34 {
                let p = CGFloat((time - landT) / 0.34)
                return 6.0 * sin(p * .pi * 1.5) * exp(-p * 3.0)
            }
            return 0
        case .sleepLoop:
            return 0
        case .wakeUpToChair:
            let offT = tC_StretchEnd + 0.14
            if time >= offT && time < offT + 0.30 {
                let p = CGFloat((time - offT) / 0.30)
                return -3.2 * sin(p * .pi) * exp(-p * 2.5)
            }
            return 0
        }
    }

    // Turntable yaw: 0 = right, pi/2 = front, pi = left
    var turn: CGFloat {
        switch stage {
        case .goToBed:
            let toLeft = CGFloat.pi * smooth(time, tA_HopDownEnd, tA_TurnLeftEnd)
            let faceThreeQuarter = -0.22 * CGFloat.pi * smooth(time, tA_WalkEnd, tA_FaceBedEnd)
            let sweepToFront = -0.28 * CGFloat.pi * smooth(time, tA_FaceBedEnd, tA_PeelEnd)
            return toLeft + faceThreeQuarter + sweepToFront
        case .sleepLoop:
            return CGFloat.pi / 2
        case .wakeUpToChair:
            let smoothSweep = 0.26 * CGFloat.pi * smooth(time, tC_HopOffEnd, tC_SmoothEnd - 0.12)
            let toRight = -0.76 * CGFloat.pi * smooth(time, tC_SmoothEnd, tC_TurnRightEnd)
            return CGFloat.pi / 2 + smoothSweep + toRight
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
            let bedHop = smooth(time, tA_PeelEnd + 0.08, tA_HopBedEnd - 0.28)
            let bedArc = 4 * bedHop * (1 - bedHop)

            let floorX = rightOriginX + 342 + 42 * slide - walkDistance
            let x = floorX + (bedTarget.x - floorX) * bedHop
            let baseY = 177 + (floorHipY - 177) * land - 26 * chairArc
            let y = baseY + (bedTarget.y - baseY) * bedHop - 34 * bedArc + mattressBounce
            return CGPoint(x: x, y: y)

        case .sleepLoop:
            return CGPoint(x: Self.bedLieHip.x, y: Self.bedLieHip.y - 1.5 * sleepBreath)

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
            let bedY = bedTarget.y - 1.5 * sleepBreath * lyingFactor
            let bedToFloorY = bedY + (floorHipY - bedY) * offHop - 28 * offArc
            let y = bedToFloorY + (177 - bedToFloorY) * jump - 26 * jumpArc
            return CGPoint(x: x, y: y)
        }
    }

    var uprightHead: CGPoint {
        let hopLean: CGFloat = stage == .goToBed
            ? 7 * (smooth(time, 0.14, 0.34) - smooth(time, 0.34, tA_HopDownEnd - 0.06))
            : 0
        let blanketLean: CGFloat
        switch stage {
        case .goToBed:
            blanketLean = smooth(time, tA_FaceBedEnd, tA_FaceBedEnd + 0.22)
                - smooth(time, tA_PeelEnd - 0.18, tA_PeelEnd)
        case .sleepLoop:
            blanketLean = 0
        case .wakeUpToChair:
            blanketLean = smooth(time, tC_HopOffEnd, tC_HopOffEnd + 0.18)
                - smooth(time, tC_SmoothEnd - 0.18, tC_SmoothEnd)
        }
        let nuzzleX: CGFloat = (stage == .goToBed && time >= tA_LieEnd - 0.34 && time < tA_LieEnd)
            ? 3.0 * sin(CGFloat((time - (tA_LieEnd - 0.34)) / 0.34) * .pi * 2) : 0
        return CGPoint(
            x: hip.x + facing * (-13 * seatedOnChair + hopLean + 6 * blanketLean) + nuzzleX,
            y: hip.y - 98 + 5 * blanketLean
        )
    }

    var worldHead: CGPoint {
        uprightHead.rotated(around: hip, by: bodyAngle)
    }

    // MARK: - Facial Expression & Floating Zzz Particles

    struct FaceState {
        let eyesClosed: CGFloat // 0 = wide alert, 0.42 = sleepy droop, 0.52 = groggy wake, 1.0 = peaceful closed arcs
        let yawn: CGFloat       // 0...1 small sleepy yawn on bed
        let blush: CGFloat      // 0...1 soft rosy sleep blush
        let smile: CGFloat      // 0...1 refreshed wake-up smile
    }

    var faceState: FaceState {
        switch stage {
        case .goToBed:
            let drowsy = 0.42 * smooth(time, 0.40, 1.50)
            let closing = smooth(time, tA_LieEnd - 0.40, tA_LieEnd + 0.22)
            let yStart = tA_HopBedEnd - 0.35
            let yEnd = tA_HopBedEnd + 0.35
            let yawn: CGFloat = (time >= yStart && time <= yEnd)
                ? sin(CGFloat((time - yStart) / (yEnd - yStart)) * .pi) : 0
            let blush = 0.42 * smooth(time, tA_LieEnd - 0.20, goToBedDuration)
            return FaceState(eyesClosed: max(drowsy, closing), yawn: yawn, blush: blush, smile: 0)

        case .sleepLoop:
            return FaceState(eyesClosed: 1.0, yawn: 0, blush: 0.44, smile: 0)

        case .wakeUpToChair:
            let openToGroggy = smooth(time, 0.06, 0.42)
            let clearUp = smooth(time, 1.02, 1.48)
            let baseClosed = (1 - 0.48 * openToGroggy) * (1 - clearUp)
            var blink: CGFloat = 0
            for (bs, be) in [(0.48, 0.64), (0.86, 1.00)] {
                if time >= bs && time <= be {
                    blink = max(blink, sin(CGFloat((time - bs) / (be - bs)) * .pi))
                }
            }
            let stretchSmile = smooth(time, tC_SitUpEnd, tC_SitUpEnd + 0.20)
                - 0.50 * smooth(time, tC_StretchEnd, tC_HopOffEnd)
            let blush = 0.44 * (1 - smooth(time, 0.45, 1.65))
            return FaceState(
                eyesClosed: min(1, max(baseClosed, blink * 0.90)),
                yawn: 0,
                blush: blush,
                smile: max(0, stretchSmile)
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
        let origin = CGPoint(x: worldHead.x + 6, y: worldHead.y - 42)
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
            let x = origin.x + Self.zzzDriftXPx * p + Self.zzzSwayAmplitudePx * sin(p * .pi * 2 + CGFloat(i))
            let y = origin.y - Self.zzzRisePx * p
            let baseSize = Self.zzzSizes[i % Self.zzzSizes.count]
            let size = baseSize * (0.58 + 0.58 * p)
            let rotation = Self.zzzMaxTiltRad * sin(p * .pi * 2 + CGFloat(i) * 1.2)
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
        let inFrontOfBlanket: Bool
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

        let sideView = abs(facing)
        let spread = 21 * (1 - 0.52 * lyingFactor)
        let standRootX = hip.x + side * (3 * sideView + spread * front)
        let localRootX = standRootX * (1 - seatedOnChair) + (hip.x + (side < 0 ? 14 : 21)) * seatedOnChair
        let localRootY = hip.y - footLift - (side > 0 ? 9 * seatedOnChair : 0)

        let seatAngle: CGFloat = side < 0 ? atan2(15.0, 61.0) : 0.15
        let clampedDx = max(-Self.legLength * 0.88, min(Self.legLength * 0.88, dx))
        let walkAngle = acos(clampedDx / Self.legLength)
        let bedLegAngle: CGFloat = CGFloat.pi / 2 - 0.12 * side * (1 - lyingFactor)
        let uprightAngle = (walkAngle + (bedLegAngle - walkAngle) * onBed) * (1 - seatedOnChair) + seatAngle * seatedOnChair

        let rotatedRoot = CGPoint(x: localRootX, y: localRootY).rotated(around: hip, by: bodyAngle)
        return Limb(root: rotatedRoot, angle: uprightAngle + bodyAngle, reflected: side > 0, inFrontOfBlanket: false)
    }

    private var standingBlanketSweepWeight: CGFloat {
        switch stage {
        case .goToBed:
            return max(0, min(1, smooth(time, tA_FaceBedEnd, tA_FaceBedEnd + 0.14) - smooth(time, tA_PeelEnd - 0.10, tA_PeelEnd + 0.04)))
        case .sleepLoop:
            return 0
        case .wakeUpToChair:
            return max(0, min(1, smooth(time, tC_HopOffEnd, tC_HopOffEnd + 0.14) - smooth(time, tC_SmoothEnd - 0.10, tC_SmoothEnd + 0.04)))
        }
    }

    private var lyingBlanketPullWeight: CGFloat {
        switch stage {
        case .goToBed:
            return max(0, min(1, smooth(time, tA_LieEnd, tA_LieEnd + 0.16) - smooth(time, goToBedDuration - 0.12, goToBedDuration)))
        case .sleepLoop:
            return 0
        case .wakeUpToChair:
            return max(0, min(1, smooth(time, tC_WakeEnd, tC_WakeEnd + 0.12) - smooth(time, tC_PushOpenEnd - 0.08, tC_PushOpenEnd + 0.04)))
        }
    }

    private var eyeRubWeight: CGFloat {
        guard stage == .wakeUpToChair else { return 0 }
        return smooth(time, 0.34, 0.52) - smooth(time, 0.96, 1.16)
    }

    private var stretchWeight: CGFloat {
        guard stage == .wakeUpToChair else { return 0 }
        return smooth(time, tC_SitUpEnd + 0.04, tC_SitUpEnd + 0.24) - smooth(time, tC_StretchEnd - 0.22, tC_StretchEnd)
    }

    func arm(side: CGFloat) -> Limb {
        let sideView = abs(facing)
        let walking = isWalking ? min(1, walkStep, totalSteps - walkStep) : 0
        let swing = side * facing * 0.38 * cos(walkStep * .pi) * walking
        let restAngle = CGFloat.pi / 2 - 0.16 * facing + swing
        let seatedAngle: CGFloat = side < 0 ? atan2(28.0, 61.0) : 0.65
        var localAngle = restAngle + seatedOnChair * (seatedAngle - restAngle)

        if onBed > 0 {
            let bedSitAngle = CGFloat.pi / 2 - side * 0.18
            let bedLieAngle = CGFloat.pi / 2 + side * 0.08
            let bedAngle = bedSitAngle + (bedLieAngle - bedSitAngle) * lyingFactor
            localAngle = localAngle + onBed * (bedAngle - localAngle)
        }
        if stretchWeight > 0 {
            let stretchTarget = CGFloat.pi / 2 - side * Self.stretchAbductionAngle
            localAngle = localAngle + stretchWeight * (stretchTarget - localAngle)
        }

        let tuck = side > 0 ? 37 * seatedOnChair : 0
        let shoulderSpread = 45 * (1 - 0.36 * lyingFactor)
        let localRoot = CGPoint(x: hip.x + side * (24 * sideView + shoulderSpread * front) - tuck, y: hip.y - 60)
        let rotatedRoot = localRoot.rotated(around: hip, by: bodyAngle)
        let worldAngle = localAngle + bodyAngle

        if side > 0 {
            // Standing in front of bed: smooth lower-front sweep across blanket (face stays 100% clear)
            let sweepW = standingBlanketSweepWeight
            if sweepW > 0.001 && onBed < 0.5 {
                let open = blanketOpenProgress
                let sweepAngle = (CGFloat.pi - 0.10) * (1 - open) + 0.18 * open
                let sweepRoot = CGPoint(x: hip.x - 4 + 14 * open, y: hip.y - 60)
                let finalRoot = rotatedRoot.toward(sweepRoot, sweepW)
                let finalAngle = worldAngle + sweepW * (sweepAngle - worldAngle)
                return Limb(root: finalRoot, angle: finalAngle, reflected: open < 0.5, inFrontOfBlanket: true)
            }

            // Lying in bed: pulling blanket up, cozy cuff paw while asleep, waking eye-rub, pushing blanket open
            let inBedSleepWindow = (stage == .sleepLoop)
                || (stage == .goToBed && time >= tA_LieEnd)
                || (stage == .wakeUpToChair && time < tC_PushOpenEnd)
            if inBedSleepWindow {
                let activeW: CGFloat
                if stage == .goToBed {
                    activeW = smooth(time, tA_LieEnd, tA_LieEnd + 0.18)
                } else if stage == .sleepLoop {
                    activeW = 1
                } else {
                    activeW = 1 - smooth(time, tC_PushOpenEnd - 0.12, tC_PushOpenEnd + 0.04)
                }

                let pullW = lyingBlanketPullWeight
                let rubW = eyeRubWeight

                let sleepShoulder = CGPoint(x: 248, y: 162 - 1.5 * sleepBreath)
                let sleepAngle: CGFloat = CGFloat.pi + 0.12

                let open = blanketOpenProgress
                let pullShoulder = CGPoint(x: 236 + 22 * open, y: 146)
                let pullAngle: CGFloat = 2.78 * (1 - open) + 0.14 * open

                let rubShoulder = CGPoint(x: 226, y: 154)
                let rubTarget = CGPoint(
                    x: worldHead.x - 4 + 4.5 * cos(CGFloat(time) * 14.0),
                    y: worldHead.y - 6 + 4.5 * sin(CGFloat(time) * 14.0)
                )
                let rubAngle = atan2(rubTarget.y - rubShoulder.y, rubTarget.x - rubShoulder.x)

                let baseSh = sleepShoulder.toward(pullShoulder, pullW).toward(rubShoulder, rubW)
                let baseAng = sleepAngle + pullW * (pullAngle - sleepAngle)
                let targetAng = baseAng + rubW * (rubAngle - baseAng)

                let finalRoot = rotatedRoot.toward(baseSh, activeW)
                let finalAngle = worldAngle + activeW * (targetAng - worldAngle)
                let useReflected = pullW > 0.35 ? (open < 0.5) : true
                return Limb(
                    root: finalRoot,
                    angle: finalAngle,
                    reflected: useReflected,
                    inFrontOfBlanket: rubW > 0.15 || pullW > 0.15 || blanketMound > 0.55
                )
            }
        }

        return Limb(root: rotatedRoot, angle: worldAngle, reflected: side > 0, inFrontOfBlanket: false)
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
