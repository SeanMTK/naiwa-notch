import Foundation

/// Nine open-and-close jumps in three seconds, framed by the usual chair transitions.
struct FocusCelebrationState {
    static let entrance = 1.10
    static let dance = 3.0
    static let duration = 2 * entrance + dance
    let time: TimeInterval
    let label: String
    var reduced = false

    private var edge: Double { max(0, min(time, Self.duration - time)) }
    var alpha: CGFloat { min(1, edge / 0.3) }
    var transition: WaterBreak {
        WaterBreak(at: reduced ? 0 : 1.295 * min(1, edge / Self.entrance))
    }
    var dancing: Bool { !reduced && edge >= Self.entrance }
    private var beat: Double { max(0, min(9, (time - Self.entrance) * 3)) }
    private var phase: Double { beat - floor(beat) }
    private var sway: CGFloat { sin(beat * .pi) }
    var opening: CGFloat { pow(sin(phase * .pi), 2) }
    // Leave a short planted interval for takeoff and landing.
    var lift: CGFloat {
        let t = min(1, max(0, (phase - 0.08) / 0.84))
        return 4 * t * (1 - t)
    }
    var smile: CGFloat { min(1, beat * 3, (9 - beat) * 3) }
    var hip: CGPoint {
        CGPoint(x: 384 + 6 * sway, y: WaterBreak.floorY - 7 - WaterBreak.legLength - 34 * lift)
    }
    var head: CGPoint {
        CGPoint(x: hip.x + 4 * sway, y: hip.y - 98 - 3 * opening + 6 * (1 - lift) * smile)
    }

    func arm(_ side: CGFloat) -> WaterBreak.Limb {
        let rise = (1.53 + 1.18 * opening + 0.09 * sway * side) * smile
        return .init(root: CGPoint(x: hip.x + side * 45, y: hip.y - 60 - 5 * opening),
                     angle: .pi / 2 - side * rise, length: WaterBreak.armLength)
    }

    func leg(_ side: CGFloat) -> WaterBreak.Limb {
        // Alternate the leading foot; knees tuck inward on the closed beat.
        let spread = 0.86 * opening + 0.14 * side * sway * opening - 0.17 * smile * (1 - opening)
        return .init(root: CGPoint(x: hip.x + side * 24, y: hip.y),
                     angle: .pi / 2 - side * spread, length: WaterBreak.legLength)
    }
}
