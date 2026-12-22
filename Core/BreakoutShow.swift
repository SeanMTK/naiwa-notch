import Foundation

// Screen-local coordinates, with the origin at the top left.
enum BreakoutAct { case knock, laugh, roll }

struct BreakoutStage {
    let size: CGSize
    let doorway: CGPoint
    let smallHeight: CGFloat

    init(size: CGSize, doorway: CGPoint, smallHeight: CGFloat) {
        self.size = size
        self.doorway = doorway
        self.smallHeight = smallHeight
    }

    init(metrics: NotchMetrics, room: StudyRoomLayout) {
        let inset = metrics.look(for: .open).topRadius
        let offset = metrics.panelFrame.minX - metrics.screenFrame.minX
        self.init(
            size: metrics.screenFrame.size,
            doorway: CGPoint(
                x: offset + metrics.openSize.width - inset,
                y: room.right.minY + WaterBreak.floorY * room.scale),
            smallHeight: 208 * room.scale)
    }

    var destination: CGRect {
        let height = min(sqrt(size.width * size.height * 0.34 / 0.91), size.height * 0.84, size.width * 0.87)
        let width = height * 0.91
        return CGRect(
            x: (size.width - width) / 2, y: (size.height - height) * 0.64,
            width: width, height: height)
    }

    func approach(_ fraction: CGFloat) -> CGRect {
        let t = max(0, min(1, fraction))
        let target = destination
        if t == 1 { return target }
        let depth = t * t * (3 - 2 * t)
        let scale = 0.32 * depth + 0.68 * depth * depth
        let height = smallHeight + (target.height - smallHeight) * scale
        let x = doorway.x + (target.midX - doorway.x) * depth
        let bottom = doorway.y + (target.maxY - doorway.y) * (0.45 * depth + 0.55 * scale)
        return CGRect(x: x - height * 0.455, y: bottom - height, width: height * 0.91, height: height)
    }
}

struct ReturnGesture {
    private var last: TimeInterval?
    private var start: TimeInterval = 0

    mutating func moved(at time: TimeInterval) -> Bool {
        if let last, time - last <= 0.13 {
            self.last = time
            return time - start >= 0.5
        }
        start = time
        last = time
        return false
    }
}

struct BreakoutFrame {
    let box: CGRect
    let opening: Double
    let hopTime: Double?
    let approach: Double
    let walk, phase, side, clock, knock, lift, tilt, blink, look: Double
    let bubble: String
    let bubbleAlpha: Double
    let finished: Bool
    let usesOverlay: Bool
}

func breakoutRamp(_ a: Double, _ b: Double, _ t: Double) -> Double {
    let f = max(0, min(1, (t - a) / (b - a)))
    return f * f * (3 - 2 * f)
}

/// All poses, impact rings and audio use the same monotonic clock.
struct BreakoutShow {
    static let period = 6.0
    static let previewEnd = 7.25
    static let taps = [0.83, 1.39]
    private var returnStart: Double?
    private var lastCue = -1

    mutating func requestReturn(at time: Double) {
        if returnStart == nil { returnStart = time }
    }

    mutating func sound(at time: Double, muted: Bool) -> Int? {
        guard returnStart == nil, time >= 3 else { return nil }
        let clock = (time - 3).truncatingRemainder(dividingBy: Self.period)
        guard let index = Self.taps.lastIndex(where: { $0 <= clock }) else { return nil }
        let cue = Int((time - 3) / Self.period) * Self.taps.count + index
        guard cue > lastCue else { return nil }
        lastCue = cue
        // Never replay a missed knock after a long main-thread stall.
        return muted || clock - Self.taps[index] > 0.12 ? nil : index
    }

    func frame(at t: Double, stage: BreakoutStage) -> BreakoutFrame {
        let returning = returnStart != nil
        let pathTime = returnStart.map { max(0, min($0, 3) - (t - $0) * 2.5) } ?? min(3, t)
        let hop = pathTime < 0.63 ? 0.96 * breakoutRamp(0.17, 0.63, pathTime) : nil
        let opening = (returning ? 1 : breakoutRamp(0, 0.21, pathTime)) - breakoutRamp(1.57, 1.92, pathTime)
        let walkOut = max(0, min(1, (pathTime - 0.63) / 0.57))
        let approach = max(0, (pathTime - 1.2) / 1.8)
        var box = stage.approach(approach)
        // Walk from the landing point to the right edge, in room art units.
        box.origin.x -= (1 - walkOut) * (730 - 384) * stage.smallHeight / 208
        // Hand over when the leading edge reaches the doorway, before the room clips it.
        let crossesDoor = box.maxX >= stage.doorway.x || pathTime >= 1.2
        let stand = breakoutRamp(2.7, 3, pathTime)
        let walk = (1 - stand) * breakoutRamp(0.63, 0.70, pathTime)
        let clock = returning ? pathTime - 3.2 : (t - 3).truncatingRemainder(dividingBy: Self.period)
        let lift = breakoutRamp(0.20, 0.62, clock) - breakoutRamp(1.66, 2.13, clock)
        var impact = 0.0
        for tap in Self.taps {
            impact += breakoutRamp(tap - 0.16, tap, clock) - breakoutRamp(tap, tap + 0.21, clock)
        }
        let tilt = breakoutRamp(1.75, 2.21, clock) - breakoutRamp(3.86, 4.23, clock)
        let blink = [0.02, 1.85, 3.23].map { max(0, 1 - abs($0 - clock) / 0.096) }.max()!
        let facing =
            (1 - breakoutRamp(1.18, 1.92, pathTime)) * (returning ? -1 + 2 * breakoutRamp(0.7, 0.62, pathTime) : 1)
        let stride = .pi * (4 * walkOut + 7 * approach)

        let alpha = breakoutRamp(2.02, 2.25, clock) - breakoutRamp(3.83, 4.13, clock)
        let text = Int(max(0, t - 3) / Self.period).isMultiple(of: 2) ? tr("抓到你玩手机了！", "Caught you on your phone!") : tr("电脑都要凉啦", "Your Mac's getting cold!")
        return BreakoutFrame(
            box: box, opening: opening, hopTime: hop, approach: approach,
            walk: walk, phase: stride, side: facing, clock: clock, knock: impact, lift: lift,
            tilt: tilt, blink: blink, look: -lift + 0.55 * tilt, bubble: text, bubbleAlpha: alpha,
            finished: returning && pathTime <= 0, usesOverlay: crossesDoor)
    }
}
