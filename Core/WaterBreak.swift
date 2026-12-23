import Foundation

// All anchors are measured in the 730 x 280 right-hand scene, in top-down coordinates.
struct WaterBreak {
    static let duration = 10.0
    static let tap = CGPoint(x: 91, y: 173)
    static let glassRest = CGPoint(x: tap.x, y: 196)
    static let chairPatch = CGRect(x: 224, y: 14, width: 226, height: 210)
    static let sprite = CGRect(x: 270, y: 28, width: 174, height: 182)
    static let shoulder = CGPoint(x: 318, y: 117)
    static let thigh = CGPoint(x: 356, y: 177)
    static let hand = CGPoint(x: 379, y: 145)
    static let toe = CGPoint(x: 417, y: 192)
    static let armLength = hypot(hand.x - shoulder.x, hand.y - shoulder.y)
    static let legLength = hypot(toe.x - thigh.x, toe.y - thigh.y)
    static let floorY: CGFloat = 284

    let time: TimeInterval

    private let pushOff: Bool

    init(at time: TimeInterval, pushOff: Bool = false) {
        self.time = time
        self.pushOff = pushOff
    }

    private func ease(_ start: Double, _ end: Double) -> CGFloat {
        let x = min(1, max(0, (time - start) / (end - start)))
        return x * x * (3 - 2 * x)
    }

    var active: CGFloat { ease(0.04, 0.20) - ease(9.80, 9.96) }
    private var seated: CGFloat { 1 - ease(0.33, 0.88) + ease(9.12, 9.67) }
    private var landing: CGFloat { ease(0.35, 0.92) }
    private var jump: CGFloat { ease(9.08, 9.65) }
    var grounded: CGFloat { landing - jump }
    private var turn: CGFloat { .pi * (ease(1.04, 1.55) - ease(6.76, 7.27)) }
    var facing: CGFloat { cos(turn) }
    var front: CGFloat { sin(turn) }

    private var reach: CGFloat { ease(3.34, 3.88) - ease(6.16, 6.68) }
    private var lift: CGFloat { ease(4.70, 5.20) - ease(5.82, 6.15) }
    var lifting: Bool { lift > 0 }
    private var sip: CGFloat {
        ease(5.13, 5.35) - 0.46 * ease(5.35, 5.49)
            + 0.46 * ease(5.49, 5.68) - ease(5.70, 5.92)
    }
    var waterLevel: CGFloat {
        ease(4.03, 4.66) - 0.5 * ease(5.22, 5.44) - 0.5 * ease(5.56, 5.79)
    }
    var stream: CGFloat { ease(3.91, 4.03) - ease(4.57, 4.69) }

    // Alternate six footfalls. The first and last are half strides, so both
    // feet can start and finish together without a slide.
    private static let stride: CGFloat = 42
    private var returning: Bool { time >= 7.27 }
    private var step: CGFloat {
        min(6, max(0, (time - (returning ? 7.27 : 1.55)) / 0.28))
    }
    private var distance: CGFloat {
        if step < 1 { return Self.stride * step * step / 2 }
        if step > 5 { return Self.stride * (5 - (6 - step) * (6 - step) / 2) }
        return Self.stride * (step - 0.5)
    }

    private var support: CGFloat {
        let index = min(5, floor(step))
        return index * Self.stride - distance
    }

    var hip: CGPoint {
        let slide = ease(0.24, 0.88) - ease(9.12, 9.76)
        let path = returning ? Self.stride * 5 - distance : distance
        let arc = 4 * (landing * (1 - landing) + jump * (1 - jump))
        let legHeight = sqrt(Self.legLength * Self.legLength - support * support)
        let floorHip = Self.floorY - 7 - legHeight
        let x = 342 + 42 * slide - path
        let y = 177 + (floorHip - 177) * grounded - 26 * arc
        return CGPoint(x: x, y: y)
    }

    var head: CGPoint {
        let lean = 7 * (ease(0.20, 0.38) - ease(0.38, 0.84))
        return CGPoint(x: hip.x + facing * (-13 * seated + lean + 8 * reach - 4 * sip),
                       y: hip.y - 98 + 5 * reach - 4 * sip)
    }

    var mouth: CGPoint {
        CGPoint(x: head.x + facing * 47, y: head.y - 3 + front * 10)
    }

    var glassAngle: CGFloat { sip * 1.05 }

    var rim: CGPoint {
        let lip = CGPoint(x: mouth.x - 17 * cos(glassAngle), y: mouth.y - 17 * sin(glassAngle))
        return Self.glassRest.toward(lip, lift)
    }

    var grip: CGPoint {
        CGPoint(x: rim.x + 16 * (cos(glassAngle) - sin(glassAngle)),
                y: rim.y + 16 * (cos(glassAngle) + sin(glassAngle)))
    }

    // Side identifies the same physical limb throughout the turn.
    // Its source image only ever rotates about its attachment point.
    struct Limb {
        let root: CGPoint
        let angle: CGFloat
        let length: CGFloat
        var tip: CGPoint {
            CGPoint(x: root.x + length * cos(angle), y: root.y + length * sin(angle))
        }
    }

    func leg(side: CGFloat) -> Limb {
        let index = min(5, floor(step))
        let phase = step - index
        let swing = (index.truncatingRemainder(dividingBy: 2) == 0) == (side < 0)
        let start = max(0, index - 1)
        let end = min(5, index + 1)
        let swingX = (start + (end - start) * phase * phase * (3 - 2 * phase)) * Self.stride - distance
        let dx = facing * (swing ? swingX : support)
        let footLift = swing ? 16 * pow(sin(phase * .pi), 2) : 0
        let rootX = hip.x + side * (3 + 21 * front) * (1 - seated) + (side < 0 ? 14 : 21) * seated
        let rootY = hip.y - footLift - (side > 0 ? 9 * seated : 0)
        let seatAngle: CGFloat = side < 0 ? atan2(15.0, 61.0) : 0.15
        let walkAngle = acos(dx / Self.legLength)
        return Limb(root: CGPoint(x: rootX, y: rootY),
                    angle: walkAngle + (seatAngle - walkAngle) * seated, length: Self.legLength)
    }

    func arm(side: CGFloat) -> Limb {
        let sideView = abs(facing)
        let walking = min(1, step, 6 - step)
        let swing = side * facing * 0.38 * cos(step * .pi) * walking
        let rest = CGFloat.pi / 2 - 0.16 * facing + swing
        let seatedAngle: CGFloat = side < 0 ? atan2(28.0, 61.0) : 0.65
        let press = pushOff ? ease(0.06, 0.29) - ease(0.37, 0.78) : 0
        let atRest = rest + seated * (seatedAngle - rest)
        let angle = atRest + press * ((side < 0 ? 1.74 : 1.29) - atRest)
        let tuck = side > 0 ? 37 * seated : 0
        let root = CGPoint(x: hip.x + side * (24 * sideView + 45 * front) - tuck,
                           y: hip.y - 60)
        guard side > 0, reach > 0 else {
            return Limb(root: root, angle: angle, length: Self.armLength)
        }

        // Lead with the shoulder to meet the glass, then follow its rim.
        // Solve the horizontal offset on a fixed-radius circle around the hand.
        let shoulderY = hip.y - 47
        let dy = grip.y - shoulderY
        let dx = sqrt(max(0, Self.armLength * Self.armLength - dy * dy))
        let target = CGPoint(x: grip.x + dx, y: shoulderY)
        let targetAngle = CGFloat.pi - asin(dy / Self.armLength)
        return Limb(root: root.toward(target, reach),
                    angle: angle + reach * (targetAngle - angle), length: Self.armLength)
    }
}

extension CGPoint {
    func toward(_ target: CGPoint, _ amount: CGFloat) -> CGPoint {
        CGPoint(x: x + amount * (target.x - x), y: y + amount * (target.y - y))
    }
}
