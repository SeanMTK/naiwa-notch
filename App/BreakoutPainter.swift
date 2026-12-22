import AppKit

private func rgb(_ color: Int, _ alpha: Double = 1) -> CGColor {
    NSColor.hex(color, alpha: alpha).cgColor
}
private func context(_ w: Int, _ h: Int) -> CGContext {
    let c = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 4 * w,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.translateBy(x: 0, y: CGFloat(h))
    c.scaleBy(x: 1, y: -1)
    return c
}
private func ellipse(
    _ c: CGContext, _ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ col: Int,
    _ alpha: Double = 1
) {
    c.setFillColor(rgb(col, alpha))
    c.fillEllipse(in: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2))
}
private func line(
    _ c: CGContext, _ x: Double, _ y: Double, _ u: Double, _ v: Double, _ width: Double, _ color: Int
) {
    c.setStrokeColor(rgb(color))
    c.setLineWidth(width)
    c.setLineCap(.round)
    c.move(to: CGPoint(x: x, y: y))
    c.addLine(to: CGPoint(x: u, y: v))
    c.strokePath()
}
private func image(_ c: CGContext, _ cg: CGImage, _ rect: CGRect) {
    c.saveGState()
    c.translateBy(x: rect.minX, y: rect.maxY)
    c.scaleBy(x: 1, y: -1)
    c.draw(cg, in: CGRect(origin: .zero, size: rect.size))
    c.restoreGState()
}

extension BreakoutFrame {
    fileprivate var bounce: Double {
        -walk * abs(sin(phase)) * 3.8 + 0.7 * sin(clock * 3.2) - 1.7 * knock
    }

    fileprivate func sprite() -> CGImage {
        let c = context(112, 96)
        c.setShouldAntialias(false)
        c.translateBy(x: 56, y: 8)
        c.scaleBy(x: 0.8, y: 0.8)
        let gold = 0xFFC72E
        let shade = 0xE9A218
        let dark = 0xCF8510
        let stride = sin(phase) * walk
        let profile = abs(side)
        let torso = 35 - 6 * profile
        let lean = walk * sin(phase + 1.4) * 2 + tilt * 3
        func leg(_ d: Double) {
            let lift = max(0, d * stride) * 7
            let x = d * (14 - 10 * profile) + d * stride * side * 12
            let y = 93 - lift
            let scale = 1 + d * stride * (1 - profile) * 0.2
            line(c, d * 12 * (1 - profile), 78 + bounce, x, y, 13, dark)
            ellipse(c, x, y, 8.4 * scale, 6.7 * scale, dark)
            ellipse(c, x - 0.8, y - 2.6, 8.1 * scale, 6.8 * scale, gold)
            if d * stride > 0.26 { ellipse(c, x, y + 1, 6 * scale, 3.7 * scale, shade) }
        }
        leg(-1)
        leg(1)
        c.translateBy(x: lean, y: bounce)
        func arm(_ d: Double) {
            let sx = d * (27 - profile * 14)
            let sy = 46.0
            let swing = -d * stride
            let raised = d < 0 ? lift : 0
            let tap = d < 0 ? knock : 0
            let x = d * (38.5 - profile * 22) + swing * side * 14 - 4 * raised * d + 6 * tap * d
            let y = 65 - 30 * raised + tap * 2 - swing * 6 * (1 - profile)
            let elbow = CGPoint(
                x: (sx + x) / 2 + d * (3 + 1.8 * raised), y: (sy + y) / 2 + 1 + 6 * raised)
            for (dx, dy, w, color) in [
                (1.0, 2.3, 12.3, dark), (1.0, 0.6, 12.0, shade), (0.0, 0.0, 11.5, gold),
            ] {
                line(c, sx + dx, sy + dy, elbow.x + dx, elbow.y + dy, w, color)
                line(c, elbow.x + dx, elbow.y + dy, x + dx, y + dy, w, color)
            }
            let r = 6.7 + 2.1 * raised + 4.8 * tap + swing * 0.7
            if raised > 0.2 { ellipse(c, x + 1.6, y + 2.1, r + 1.3, r + 1.7, 0xA8620B) }
            ellipse(c, x, y + 1.9, r + 0.5, r + 0.7, dark)
            ellipse(c, x, y - 0.3, r, r, 0xFFCC39)
            if raised > 0.35 {
                ellipse(c, x - 0.8, y + 2.6, r * 0.75, r * 0.62, 0xF6AC1D)
                for finger in [-1.0, 0, 1.0] {
                    ellipse(
                        c, x + finger * r * 0.58, y - r * 0.37 + abs(finger) * 1.2, r * 0.38, r * 0.50, 0xFFCE44
                    )
                }
                ellipse(c, x + 0.63 * r, y + 0.32 * r, r * 0.47, r * 0.40, 0xFFCE44)
                ellipse(c, x - 0.38 * r, y - 0.54 * r, 2.0, 1.65, 0xFFE492)
            }
        }
        let far: Double = side > 0 ? 1 : -1
        if profile > 0.48 { arm(far) }
        // The belly, shoulders and face pivot independently; the advancing arm is foreshortened.
        ellipse(c, 0, 63, torso, 31.7, dark)
        ellipse(c, 0, 60, torso, 32.5, shade)
        ellipse(c, -1.5, 59, torso - 1.5, 32.5, gold)
        ellipse(c, 0, 45, torso - 3.1, 27.2, gold)
        ellipse(c, side * 14, 66, 27.3 - 12 * profile, 21.4 + 0.6 * sin(clock * 3), 0xFFEAC9)
        c.saveGState()
        c.translateBy(x: side * 3, y: 37)
        c.rotate(by: tilt * 0.17)
        c.translateBy(x: 0, y: -37)
        let headR = 29 - 5 * profile
        ellipse(c, 0, 27, headR, 26, shade)
        ellipse(c, -1.5, 27, headR - 1.5, 26, gold)
        ellipse(c, -2, 33, headR - 1, 16, gold)
        let eyeSide = side < 0 ? -1.0 : 1.0
        for d in [-1.0, 1.0] {
            let s = d == eyeSide ? 1 - breakoutRamp(0.4, 0.9, profile) : 1
            if s < 0.1 { continue }
            let x = d * 14 * (1 - profile * 0.45) + side * 17
            let h = 8.1 * (1 - 0.91 * blink)
            let shift = 1.5 * look + side * 1.6
            ellipse(c, x, 20, 7.3 * s, h, 0x8AA019)
            if blink < 0.82 {
                ellipse(c, x + shift, 20.4, 3.9 * s, h * 0.53, 0x2D180D)
                ellipse(c, x + shift - 1.3, 18.7, 1.05 * s, h * 0.13, 0xFFF1B8)
            } else {
                line(c, x - 5, 20, x + 5, 20, 1.75, 0x633607)
            }
            if profile < 0.65 { ellipse(c, x + d * 3, 29, 3.4, 1.4, 0xFF9950, 0.68) }
        }
        let mx = side * 23
        let my = 33.0
        let mouth = 0xA96A07
        if profile > 0.74 { ellipse(c, mx, my - 2.5, 3.5, 2.5, shade) }
        let mw = 6.3 - profile * 2
        line(c, mx - mw, my - 2, mx - mw * 0.66, my, 2.5, mouth)
        line(c, mx - mw * 0.66, my, mx + mw * 0.66, my, 2.3, mouth)
        line(c, mx + mw * 0.66, my, mx + mw, my - 2, 2.5, mouth)
        c.restoreGState()
        ellipse(c, side * 14, 66, 27.3 - 12 * profile, 21.4 + 0.6 * sin(clock * 3), 0xFFEAC9)
        if profile <= 0.48 { arm(far) }
        arm(-far)
        return c.makeImage()!
    }
}

/// Generate a single native-resolution sprite per frame. The hit mask comes
/// from that same image, including the hand when it reaches past the body.
struct BreakoutDrawing {
    let frame: BreakoutFrame
    private let sprite: CGImage
    private let pixels: CFData
    private let rect: CGRect

    init(_ frame: BreakoutFrame) {
        self.frame = frame
        sprite = frame.sprite()
        pixels = sprite.dataProvider!.data!
        let box = frame.box
        let s = box.height / 100
        rect = CGRect(x: box.midX - 70 * s, y: box.minY - 10 * s, width: 140 * s, height: 120 * s)
    }

    func hits(_ point: CGPoint) -> Bool {
        guard rect.contains(point), let bytes = CFDataGetBytePtr(pixels) else { return false }
        let x = min(sprite.width - 1, Int((point.x - rect.minX) * CGFloat(sprite.width) / rect.width))
        let y = min(
            sprite.height - 1, Int((point.y - rect.minY) * CGFloat(sprite.height) / rect.height))
        return bytes[y * sprite.bytesPerRow + x * 4 + 3] > 0
    }

    var damage: CGRect {
        let h = frame.box.height
        // The ripple extends to the left of the hand. Only the bubble needs extra room on the right.
        let left = h * 0.08 + 8
        let right: CGFloat = frame.bubbleAlpha > 0 ? 176 : 0
        return CGRect(
            x: rect.minX - left, y: rect.minY, width: rect.width + left + right,
            height: rect.height
        ).integral
    }

    @MainActor func draw(in c: CGContext, bounds: CGRect, showBubble: Bool = true) {
        c.saveGState()
        defer { c.restoreGState() }
        c.interpolationQuality = .none
        let box = frame.box
        let clock = frame.clock
        let h = box.height
        let s = h / 100
        let shadow = 0.14 + 0.12 * frame.approach
        ellipse(c, box.midX, box.maxY, h * 0.37, h * 0.035, 0x13202C, shadow)
        ellipse(c, box.midX, box.maxY, h * 0.27, h * 0.019, 0x13202C, shadow * 0.68)
        image(c, sprite, rect)
        for tap in BreakoutShow.taps {
            let u = (clock - tap) / 0.49
            guard u >= 0 && u < 1 else { continue }
            let x = box.midX - 40.5 * s
            let y = box.minY + 35 * s
            c.saveGState()
            c.setAlpha(1 - u * u)
            for j in 0...1 {
                let r = (13 + u * 21 - Double(j) * 5.5) * s
                let block = 5.0
                c.setFillColor(rgb(j == 0 ? 0xFFFEF1 : 0xCFFCFB))
                for i in 0..<180 {
                    let angle = Double(i) * Double.pi / 90
                    if j == 1 && sin(3 * angle) < 0.22 { continue }
                    c.fill(
                        CGRect(
                            x: floor((x + cos(angle) * r) / block) * block,
                            y: floor((y + sin(angle) * r) / block) * block, width: block, height: block))
                }
            }
            for a in [-2.8, -2.32, -1.82] {
                let inner = (22 + 10 * u) * s
                let outer = inner + (8 - 6 * u) * s
                line(
                    c, x + inner * cos(a), y + inner * sin(a), x + outer * cos(a), y + outer * sin(a), 7,
                    0xFFCC47)
            }
            c.restoreGState()
        }

        let alpha = frame.bubbleAlpha
        if showBubble && alpha > 0 {
            c.setAlpha(alpha)
            c.translateBy(x: 0, y: 14 * (1 - alpha) + 2 * sin((clock + 3) * 3))
            StageCanvas.bubble(frame.bubble, near: box, in: bounds)
        }
    }
}
