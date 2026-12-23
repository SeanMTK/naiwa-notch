import AppKit

// The scene and the character share the same top-down source coordinates.
final class FrogPainter {
    private static let surface = CGRect(x: 0, y: -32, width: 520, height: 368)
    // Covers left (786) + maximum walkway (185) + right (730) = 1701 source units.
    private static let fullSurface = CGRect(x: 0, y: -32, width: 1704, height: 368)

    private let ink = CGContext(data: nil, width: 520, height: 368, bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    private let fullInk = CGContext(data: nil, width: 1704, height: 368, bitsPerComponent: 8,
                                    bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    private let sprite: CGImage
    var darkHardware = false
    var wearingHeadphones = false
    private let dumbbell: CGImage
    private let armMask: CGPath
    private let legMask: CGPath

    init(sprite: CGImage, dumbbell: CGImage) {
        self.sprite = sprite
        self.dumbbell = dumbbell
        // Trace the curved arm and the entire leg including the original fingers
        // and toes. The rounded roots overlap the body throughout the rotation.
        let arm = CGMutablePath()
        arm.move(to: CGPoint(x: 303, y: 121))
        arm.addCurve(to: CGPoint(x: 334, y: 113), control1: CGPoint(x: 298, y: 99),
                     control2: CGPoint(x: 326, y: 96))
        arm.addCurve(to: CGPoint(x: 369, y: 136), control1: CGPoint(x: 345, y: 130),
                     control2: CGPoint(x: 346, y: 128))
        arm.addCurve(to: CGPoint(x: 385, y: 143), control1: CGPoint(x: 382, y: 129),
                     control2: CGPoint(x: 389, y: 134))
        arm.addLine(to: CGPoint(x: 388, y: 148))
        arm.addLine(to: CGPoint(x: 381, y: 158))
        arm.addCurve(to: CGPoint(x: 303, y: 121), control1: CGPoint(x: 349, y: 161),
                     control2: CGPoint(x: 317, y: 154))
        arm.closeSubpath()
        armMask = arm

        let leg = CGMutablePath()
        leg.move(to: CGPoint(x: 340, y: 177))
        leg.addCurve(to: CGPoint(x: 411, y: 180), control1: CGPoint(x: 351, y: 155),
                     control2: CGPoint(x: 386, y: 159))
        leg.addLine(to: CGPoint(x: 423, y: 182))
        leg.addLine(to: CGPoint(x: 424, y: 199))
        leg.addLine(to: CGPoint(x: 352, y: 197))
        leg.addQuadCurve(to: CGPoint(x: 340, y: 177), control: CGPoint(x: 338, y: 192))
        leg.closeSubpath()
        legMask = leg

        for (ctx, rect) in [(ink, Self.surface), (fullInk, Self.fullSurface)] {
            ctx.translateBy(x: 0, y: rect.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.interpolationQuality = .none
            ctx.setShouldAntialias(false)
            ctx.setLineCap(.round)
        }
    }

    func drawCelebration(_ pose: FocusCelebrationState, in layout: StudyRoomLayout) {
        let hop = pose.transition
        guard hop.active > 0 else { return }
        ink.clear(Self.surface)
        ink.saveGState()
        ink.setAlpha(hop.active)
        ink.beginTransparencyLayer(auxiliaryInfo: nil)
        if pose.dancing {
            let h = pose.head
            for side: CGFloat in [-1, 1] {
                let limb = pose.leg(side)
                drawLimb(in: ink, root: limb.root, angle: limb.angle, reflected: side < 0, arm: false, depth: 0)
            }
            drawTorso(in: ink, head: h, hip: pose.hip, d: 0, bellyAlpha: 1)
            for side: CGFloat in [-1, 1] {
                let arm = pose.arm(side)
                drawLimb(in: ink, root: arm.root, angle: arm.angle, reflected: side < 0, arm: true, depth: 0)
                let x = h.x + 23 * side
                oval(in: ink, x, h.y - 17, 15, 15, 0x819c39)
                oval(in: ink, x, h.y - 17, 8, 9, 0x302012)
                oval(in: ink, x - 2, h.y - 20, 2.6, 2.6, 0xfff7d7)
                oval(in: ink, x + 6 * side, h.y + 5, 8, 4, 0xf47851, alpha: 0.68 * pose.smile)
            }
            let width = 7 + 15 * pose.smile
            let y = h.y + 7 - 5 * pose.smile
            let mouth = CGMutablePath()
            mouth.move(to: CGPoint(x: h.x - width, y: y))
            mouth.addQuadCurve(to: CGPoint(x: h.x + width, y: y), control: CGPoint(x: h.x, y: y + 4))
            mouth.addQuadCurve(to: CGPoint(x: h.x - width, y: y),
                               control: CGPoint(x: h.x, y: y + 5 + (28 + 7 * pose.opening) * pose.smile))
            ink.saveGState()
            ink.addPath(mouth)
            ink.clip()
            color(in: ink, 0x512413)
            ink.fill(mouth.boundingBox)
            oval(in: ink, h.x, y + 19, 13, 7, 0xfa8670)
            ink.restoreGState()
            if wearingHeadphones {
                drawHeadphones(in: ink, head: h, facing: 0, rear: 0, tilt: 0)
            }
        } else {
            drawFrog(hop)
        }
        ink.endTransparencyLayer()
        ink.restoreGState()
        guard let frame = ink.makeImage() else { return }
        let travel = hop.grounded
        let offset = (layout.walkway.midX - layout.right.minX - 384 * layout.scale) * travel
        let rect = layout.roomRect(Self.surface).offsetBy(dx: offset, dy: -120 * travel * (1 - travel) * layout.scale)
        let shadow = layout.roomRect(CGRect(x: hop.hip.x - 60, y: 276, width: 120, height: 16)).offsetBy(dx: offset, dy: 0)
        NSColor.hex(0x472719, alpha: 0.24 * travel * (1 - 0.55 * pose.lift)).setFill()
        NSBezierPath(ovalIn: shadow.insetBy(dx: 5 * pose.lift, dy: 0)).fill()
        NSImage(cgImage: frame, size: Self.surface.size).draw(in: rect, from: .zero, operation: .sourceOver,
            fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
    }

    // MARK: - WaterBreak Rendering (Preserved)

    func draw(_ pose: WaterBreak, in layout: StudyRoomLayout) {
        ink.clear(Self.surface)
        if pose.grounded > 0 {
            oval(in: ink, pose.hip.x, WaterBreak.floorY, 64, 8, 0x472719, alpha: 0.22 * pose.grounded)
        }
        drawWater(pose)
        if pose.active > 0 {
            ink.saveGState()
            ink.setAlpha(pose.active)
            ink.beginTransparencyLayer(auxiliaryInfo: nil)
            drawFrog(pose)
            ink.endTransparencyLayer()
            ink.restoreGState()
        }
        guard let frame = ink.makeImage() else { return }
        let image = NSImage(cgImage: frame, size: Self.surface.size)
        image.draw(in: layout.roomRect(Self.surface), from: .zero, operation: .sourceOver,
                   fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
    }

    // MARK: - DumbbellFly Rendering (Full-Room Lateral Raise Workout)

    func draw(_ pose: DumbbellFly, in layout: StudyRoomLayout, bounds: CGRect, cameraHeight: CGFloat) {
        fullInk.clear(Self.fullSurface)
        if pose.grounded > 0 {
            oval(in: fullInk, pose.hip.x, DumbbellFly.floorY, 64, 8, 0x472719, alpha: 0.22 * pose.grounded)
        }
        if pose.active > 0 {
            fullInk.saveGState()
            fullInk.setAlpha(pose.active)
            fullInk.beginTransparencyLayer(auxiliaryInfo: nil)
            drawFlyFrog(pose)
            fullInk.endTransparencyLayer()
            fullInk.restoreGState()
        }
        if let frame = fullInk.makeImage() {
            let image = NSImage(cgImage: frame, size: Self.fullSurface.size)
            image.draw(in: layout.fullRoomRect(Self.fullSurface), from: .zero, operation: .sourceOver,
                       fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
        }

        let bubble = pose.bubbleState
        if bubble.alpha > 0.01 {
            drawSpeechBubble(text: DumbbellFly.bubbleText, alpha: bubble.alpha, scale: bubble.scale,
                             pose: pose, in: layout, bounds: bounds, cameraHeight: cameraHeight)
        }
    }

    // MARK: - BedtimeSleep Rendering (Supine Belly-Up Sleep, Breathing Bulge & Floating Zzz)

    func draw(_ pose: BedtimeSleep, in layout: StudyRoomLayout) {
        fullInk.clear(Self.fullSurface)
        drawBedtimeScene(pose)
        if let frame = fullInk.makeImage() {
            let image = NSImage(cgImage: frame, size: Self.fullSurface.size)
            image.draw(in: layout.fullRoomRect(Self.fullSurface), from: .zero, operation: .sourceOver,
                       fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
        }
        drawSleepZzz(pose, in: layout)
    }

    private func drawBedtimeScene(_ pose: BedtimeSleep) {
        let armL = pose.arm(side: -1)
        let armR = pose.arm(side: 1)
        let legL = pose.leg(side: -1)
        let legR = pose.leg(side: 1)
        let near: CGFloat = pose.facing >= 0 ? -1 : 1
        let far = -near
        let depth = abs(pose.facing)
        let nearArm = near < 0 ? armL : armR
        let farArm = far < 0 ? armL : armR
        let nearLeg = near < 0 ? legL : legR
        let farLeg = far < 0 ? legL : legR

        if pose.grounded > 0 {
            oval(in: fullInk, pose.hip.x, BedtimeSleep.floorY, 64, 8, 0x472719, alpha: 0.22 * pose.grounded)
        }
        if pose.lyingFactor > 0.05 {
            oval(in: fullInk, 254, 183, 98 * pose.lyingFactor, 6, 0x3b4d4c, alpha: 0.20 * pose.lyingFactor)
        }

        if pose.active > 0 {
            fullInk.saveGState()
            fullInk.setAlpha(pose.active)
            fullInk.beginTransparencyLayer(auxiliaryInfo: nil)
            drawLimb(in: fullInk, root: farArm.root, angle: farArm.angle, reflected: farArm.reflected, arm: true, depth: depth)
            drawLimb(in: fullInk, root: farLeg.root, angle: farLeg.angle, reflected: farLeg.reflected, arm: false, depth: depth)
            drawSleepTorsoAndFace(pose)
            if depth < 0.55 {
                fullInk.saveGState()
                fullInk.setAlpha(1 - depth / 0.55)
                drawLimb(in: fullInk, root: farLeg.root, angle: farLeg.angle, reflected: farLeg.reflected, arm: false, depth: 0)
                drawLimb(in: fullInk, root: farArm.root, angle: farArm.angle, reflected: farArm.reflected, arm: true, depth: 0)
                fullInk.restoreGState()
            }
            drawLimb(in: fullInk, root: nearLeg.root, angle: nearLeg.angle, reflected: nearLeg.reflected, arm: false, depth: 0)
            drawLimb(in: fullInk, root: nearArm.root, angle: nearArm.angle, reflected: nearArm.reflected, arm: true, depth: 0)
            fullInk.endTransparencyLayer()
            fullInk.restoreGState()
        }
    }

    private func drawSleepTorsoAndFace(_ pose: BedtimeSleep) {
        let head = pose.uprightHead
        let hip = pose.hip
        let d = pose.facing
        let f = pose.front
        let face = pose.faceState
        let bulge = pose.bellyBulgePx

        fullInk.saveGState()
        fullInk.translateBy(x: hip.x, y: hip.y)
        fullInk.rotate(by: pose.bodyAngle)
        fullInk.translateBy(x: -hip.x, y: -hip.y)

        // Torso with breathing round-belly expansion visible from the side when lying face-up
        let body = CGMutablePath()
        body.move(to: CGPoint(x: head.x, y: head.y - 44))
        for side: CGFloat in [1, -1] {
            let bellyExtra = (side * d > 0.2) ? bulge * max(0, side * d) : 0
            let crown = CGPoint(x: head.x, y: head.y - 44)
            let cheek = CGPoint(x: head.x + 43 * side, y: head.y + 3)
            let flank = CGPoint(x: hip.x + (64 + bellyExtra) * side + 3 * d, y: hip.y - 34)
            let base = CGPoint(x: hip.x, y: hip.y + 17)
            let brow = CGPoint(x: head.x + 28 * side, y: crown.y)
            let temple = CGPoint(x: cheek.x - 2 * side, y: head.y - 25)
            let chin = CGPoint(x: cheek.x - side * max(0, side * d) * 13, y: head.y + 26)
            let chest = CGPoint(x: flank.x + bellyExtra * 0.25 * side, y: hip.y - 70)
            let thigh = CGPoint(x: flank.x, y: hip.y + 9)
            let bottom = CGPoint(x: hip.x + 31 * side, y: base.y)
            if side > 0 {
                body.addCurve(to: cheek, control1: brow, control2: temple)
                body.addCurve(to: flank, control1: chin, control2: chest)
                body.addCurve(to: base, control1: thigh, control2: bottom)
            } else {
                body.addCurve(to: flank, control1: bottom, control2: thigh)
                body.addCurve(to: cheek, control1: chest, control2: chin)
                body.addCurve(to: crown, control1: temple, control2: brow)
            }
        }
        fullInk.saveGState()
        fullInk.addPath(body)
        fullInk.clip()
        for (dx, dy, tint) in [(0.0, 0.0, 0x985719), (2.0, -3.0, 0xd18d26),
                               (6.0, -7.0, 0xeaa435), (11.0, -12.0, 0xf9be46)] {
            fullInk.saveGState()
            fullInk.translateBy(x: dx * d, y: dy)
            color(in: fullInk, tint)
            fullInk.addPath(body)
            fullInk.fillPath()
            fullInk.restoreGState()
        }
        oval(in: fullInk, head.x, head.y, 41, 41, 0xf9be46)
        oval(in: fullInk, hip.x + (43 + bulge * 0.50) * d, hip.y - 38,
             35 + bulge * 0.34, 38 + bulge * 0.12, 0xffdbab)
        fullInk.restoreGState()

        let side: CGFloat = d < 0 ? -1 : 1
        let profile = abs(d)
        let useProceduralProfileFace = pose.lyingFactor > 0.08
            || face.eyesClosed > 0.12
            || face.smile > 0.08
            || face.yawn > 0.08
            || face.sideGlance > 0.05

        if profile > 0.86 && !useProceduralProfileFace {
            fullInk.saveGState()
            fullInk.setAlpha(min(1, (profile - 0.86) / 0.14))
            fullInk.translateBy(x: head.x, y: head.y)
            fullInk.scaleBy(x: side, y: 1)
            fullInk.translateBy(x: -329, y: -79)
            fullInk.clip(to: [CGRect(x: 311, y: 34, width: 68, height: 6),
                              CGRect(x: 275, y: 40, width: 104, height: 51)])
            stamp(in: fullInk)
            fullInk.restoreGState()
        }

        if profile < 1 || useProceduralProfileFace {
            let alpha: CGFloat = useProceduralProfileFace ? 1.0 : min(1, (1 - profile) / 0.14)
            fullInk.saveGState()
            fullInk.setAlpha(alpha)
            for near in [true, false] {
                let size = near ? 1 : min(1, (0.6 - profile) / 0.44)
                if size < 0.1 { continue }
                let offset = near ? 17 - 40 * pow(1 - profile, 2) : 23 + 30 * profile
                let x = head.x + side * offset
                if face.eyesClosed >= 0.88 {
                    oval(in: fullInk, x, head.y - 17, 14 * size, 13, 0x819c39, alpha: 0.72)
                    let lid = CGMutablePath()
                    lid.move(to: CGPoint(x: x - 11 * size, y: head.y - 16))
                    lid.addQuadCurve(to: CGPoint(x: x + 11 * size, y: head.y - 16),
                                     control: CGPoint(x: x, y: head.y - 10))
                    fullInk.setStrokeColor(red: 0x3b / 255.0, green: 0x26 / 255.0, blue: 0x14 / 255.0, alpha: 1)
                    fullInk.setLineWidth(3.2)
                    fullInk.addPath(lid)
                    fullInk.strokePath()
                } else {
                    let glanceShift = -5.2 * face.sideGlance * size
                    oval(in: fullInk, x, head.y - 17, 15 * size, 15, 0x819c39)
                    if face.sideGlance > 0.1 {
                        // Subtle brighter sclera crescent opposite the side-glancing pupil ("惊鸿一瞥")
                        oval(in: fullInk, x + 5.5 * face.sideGlance * size, head.y - 17, 6.5 * size, 9, 0x99b852, alpha: 0.72 * face.sideGlance)
                    }
                    oval(in: fullInk, x + 2 * d + glanceShift, head.y - 17 + 1.5 * face.sideGlance, 8 * size, 9, 0x302012)
                    oval(in: fullInk, x + 2 * d + glanceShift, head.y - 20 + 1.5 * face.sideGlance, 2 * size, 2, 0xeac987)
                    if face.eyesClosed > 0.08 {
                        let lidDrop = 3 + 22 * face.eyesClosed
                        fullInk.saveGState()
                        fullInk.clip(to: CGRect(x: x - 16 * size, y: head.y - 34, width: 32 * size, height: lidDrop))
                        oval(in: fullInk, x, head.y - 17, 16 * size, 16, 0xf9be46)
                        fullInk.restoreGState()
                        line(in: fullInk,
                             CGPoint(x: x - 12 * size, y: head.y - 34 + lidDrop),
                             CGPoint(x: x + 12 * size, y: head.y - 34 + lidDrop),
                             width: face.sideGlance > 0.2 ? 3.0 : 2.6, color: 0x5c3615, alpha: min(1, face.eyesClosed * 2))
                    }
                }
            }

            if face.blush > 0.05 {
                if f > 0.4 {
                    oval(in: fullInk, head.x - 28, head.y + 1, 7.5, 4.5, 0xef7456, alpha: face.blush * 0.75)
                    oval(in: fullInk, head.x + 28, head.y + 1, 7.5, 4.5, 0xef7456, alpha: face.blush * 0.75)
                } else {
                    oval(in: fullInk, head.x + 12 * side, head.y + 4, 7.0, 4.5, 0xef7456, alpha: face.blush * 0.72)
                }
            }

            let mouth = CGPoint(x: head.x + d * 47, y: head.y - 3 + max(0, f) * 10)
            oval(in: fullInk, mouth.x - 6 * d, mouth.y, 10, 7, 0xf9be46)
            if face.yawn > 0.15 {
                let r = 3.5 + 5.0 * face.yawn
                oval(in: fullInk, mouth.x - 6 * d, mouth.y + 1, r * 0.85, r, 0x663a13)
                oval(in: fullInk, mouth.x - 6 * d, mouth.y + 2, r * 0.52, r * 0.65, 0xd86b54)
            } else if face.eyesClosed >= 0.85 || face.smile > 0.15 {
                let curveDepth = face.smile > 0.15 ? (5.5 * face.smile) : 3.4
                let sm = CGMutablePath()
                sm.move(to: CGPoint(x: mouth.x - 6 * d - 7, y: mouth.y - 0.5))
                sm.addQuadCurve(to: CGPoint(x: mouth.x - 6 * d + 7, y: mouth.y - 0.5),
                                control: CGPoint(x: mouth.x - 6 * d, y: mouth.y + curveDepth))
                fullInk.setStrokeColor(red: 0x66 / 255.0, green: 0x3a / 255.0, blue: 0x13 / 255.0, alpha: 1)
                fullInk.setLineWidth(3)
                fullInk.addPath(sm)
                fullInk.strokePath()
            } else {
                line(in: fullInk,
                     CGPoint(x: mouth.x - 6 * d - 7, y: mouth.y),
                     CGPoint(x: mouth.x - 6 * d + 7, y: mouth.y),
                     width: 3, color: 0x663a13)
            }
            fullInk.restoreGState()
        }
        fullInk.restoreGState()
    }

    private func drawSleepZzz(_ pose: BedtimeSleep, in layout: StudyRoomLayout) {
        let glyphs = pose.zzzGlyphs
        guard !glyphs.isEmpty, let cg = NSGraphicsContext.current?.cgContext else { return }
        let s = layout.scale
        for z in glyphs {
            let screenPt = layout.fullRoomPoint(z.pos)
            let fontSize = max(7.5, z.size * s)
            let font = NSFont.systemFont(ofSize: fontSize, weight: .heavy)
            let ch = (z.uppercase ? "Z" : "z") as NSString
            let outlineAttrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.hex(0x6B4A2B, alpha: z.alpha * 0.90),
                .strokeColor: NSColor.hex(0x6B4A2B, alpha: z.alpha * 0.90),
                .strokeWidth: 7.0
            ]
            let fillAttrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.hex(0xFFF5C7, alpha: z.alpha)
            ]
            let sz = ch.size(withAttributes: fillAttrs)
            let pt = CGPoint(x: -sz.width / 2, y: -sz.height / 2)

            cg.saveGState()
            cg.setShouldAntialias(true)
            cg.translateBy(x: screenPt.x, y: screenPt.y)
            cg.rotate(by: z.rotation)
            ch.draw(at: pt, withAttributes: outlineAttrs)
            ch.draw(at: pt, withAttributes: fillAttrs)
            cg.restoreGState()
        }
    }

    // MARK: - Shared Primitive Helpers

    private func stamp(in ctx: CGContext) {
        let rect = WaterBreak.sprite
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(sprite, in: CGRect(origin: .zero, size: rect.size))
    }

    private func drawLimb(in ctx: CGContext, root: CGPoint, angle: CGFloat, reflected: Bool,
                          arm: Bool, depth: CGFloat) {
        let pivot = arm ? WaterBreak.shoulder : WaterBreak.thigh
        let tip = arm ? WaterBreak.hand : WaterBreak.toe
        let originalAngle = atan2(tip.y - pivot.y, tip.x - pivot.x)
        ctx.saveGState()
        ctx.translateBy(x: root.x, y: root.y)
        ctx.rotate(by: angle - (reflected ? .pi - originalAngle : originalAngle))
        if reflected { ctx.scaleBy(x: -1, y: 1) }
        ctx.translateBy(x: -pivot.x, y: -pivot.y)
        ctx.addPath(arm ? armMask : legMask)
        ctx.clip()
        stamp(in: ctx)
        if depth > 0 {
            ctx.setBlendMode(.sourceAtop)
            color(in: ctx, 0x99581d, alpha: depth * 0.26)
            ctx.fill(WaterBreak.sprite)
        }
        ctx.restoreGState()
    }

    private func drawDumbbell(in ctx: CGContext, pose: DumbbellFly, side: CGFloat) {
        guard pose.holdingDumbbells else { return }
        let (center, angle) = pose.dumbbellTransform(side: side)
        let rect = DumbbellFly.rightDumbbellRect
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: angle)
        if darkHardware {
            MilanoRoom.weight(in: ctx)
            ctx.restoreGState()
            return
        }
        ctx.translateBy(x: -rect.width / 2, y: rect.height / 2)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(dumbbell, in: CGRect(origin: .zero, size: rect.size))
        ctx.restoreGState()
    }

    // MARK: - WaterBreak Character

    private func drawFrog(_ pose: WaterBreak) {
        let near: CGFloat = pose.facing >= 0 ? -1 : 1
        let far = -near
        let depth = abs(pose.facing)
        let farArm = pose.arm(side: far)
        let farLeg = pose.leg(side: far)
        let nearLeg = pose.leg(side: near)
        let nearArm = pose.arm(side: near)

        drawLimb(in: ink, root: farArm.root, angle: farArm.angle, reflected: far > 0, arm: true, depth: depth)
        drawLimb(in: ink, root: farLeg.root, angle: farLeg.angle, reflected: far > 0, arm: false, depth: depth)
        drawTorso(in: ink, head: pose.head, hip: pose.hip, d: pose.facing, bellyAlpha: 1)
        drawWaterFace(pose)
        if wearingHeadphones {
            drawHeadphones(in: ink, head: pose.head, facing: pose.facing, rear: 0, tilt: 0)
        }
        // At the front of a turn both shoulders and thighs are visible.
        // Bring the far pair forward before the drawing order changes.
        if depth < 0.55 {
            ink.saveGState()
            ink.setAlpha(1 - depth / 0.55)
            drawLimb(in: ink, root: farLeg.root, angle: farLeg.angle, reflected: far > 0, arm: false, depth: 0)
            drawLimb(in: ink, root: farArm.root, angle: farArm.angle, reflected: far > 0, arm: true, depth: 0)
            ink.restoreGState()
        }
        drawLimb(in: ink, root: nearLeg.root, angle: nearLeg.angle, reflected: near > 0, arm: false, depth: 0)
        if pose.lifting { drawGlass(rim: pose.rim, tilt: pose.glassAngle, water: pose.waterLevel) }
        drawLimb(in: ink, root: nearArm.root, angle: nearArm.angle, reflected: near > 0, arm: true, depth: 0)
    }

    // MARK: - DumbbellFly Character (3D Turntable Layering + Fatigued Front Face + Sweat)

    private func drawFlyFrog(_ pose: DumbbellFly) {
        let armL = pose.arm(side: -1)
        let armR = pose.arm(side: 1)
        let legL = pose.leg(side: -1)
        let legR = pose.leg(side: 1)
        let depthAmt = abs(pose.facing)
        let bellyAlpha: CGFloat = pose.front > -0.35 ? min(1, (pose.front + 0.35) / 0.45) : 0

        if pose.front < -0.35 {
            // Back view (facing dumbbell rack): dumbbells & reaching arms sit behind the frog's back torso.
            drawDumbbell(in: fullInk, pose: pose, side: -1)
            drawLimb(in: fullInk, root: armL.root, angle: armL.angle, reflected: armL.reflected, arm: true, depth: 0)
            drawDumbbell(in: fullInk, pose: pose, side: 1)
            drawLimb(in: fullInk, root: armR.root, angle: armR.angle, reflected: armR.reflected, arm: true, depth: 0)
            drawLimb(in: fullInk, root: legL.root, angle: legL.angle, reflected: legL.reflected, arm: false, depth: 0)
            drawLimb(in: fullInk, root: legR.root, angle: legR.angle, reflected: legR.reflected, arm: false, depth: 0)
            drawTorso(in: fullInk, head: pose.head, hip: pose.hip, d: pose.facing, bellyAlpha: bellyAlpha)
            if wearingHeadphones {
                drawHeadphones(in: fullInk, head: pose.head, facing: pose.facing, rear: max(0, -pose.front), tilt: 0)
            }
        } else if pose.front > 0.35 {
            // Front view (standing lateral raises): dumbbells sandwich cleanly beneath their gripping paws.
            drawLimb(in: fullInk, root: legL.root, angle: legL.angle, reflected: legL.reflected, arm: false, depth: 0)
            drawLimb(in: fullInk, root: legR.root, angle: legR.angle, reflected: legR.reflected, arm: false, depth: 0)
            drawTorso(in: fullInk, head: pose.head, hip: pose.hip, d: pose.facing, bellyAlpha: bellyAlpha)
            drawFlyFace(pose)
            if wearingHeadphones {
                drawHeadphones(in: fullInk, head: pose.head, facing: pose.facing, rear: 0, tilt: 0)
            }
            drawDumbbell(in: fullInk, pose: pose, side: -1)
            drawLimb(in: fullInk, root: armL.root, angle: armL.angle, reflected: armL.reflected, arm: true, depth: 0)
            drawDumbbell(in: fullInk, pose: pose, side: 1)
            drawLimb(in: fullInk, root: armR.root, angle: armR.angle, reflected: armR.reflected, arm: true, depth: 0)
        } else {
            // Side profile & 3/4 transitions: true z-depth sorting.
            let farSide: CGFloat = armL.zDepth < armR.zDepth ? -1 : 1
            let nearSide: CGFloat = -farSide
            let farArm = farSide < 0 ? armL : armR
            let nearArm = nearSide < 0 ? armL : armR
            let farLeg = farSide < 0 ? legL : legR
            let nearLeg = nearSide < 0 ? legL : legR

            drawDumbbell(in: fullInk, pose: pose, side: farSide)
            drawLimb(in: fullInk, root: farArm.root, angle: farArm.angle, reflected: farArm.reflected, arm: true, depth: depthAmt)
            drawLimb(in: fullInk, root: farLeg.root, angle: farLeg.angle, reflected: farLeg.reflected, arm: false, depth: depthAmt)
            drawTorso(in: fullInk, head: pose.head, hip: pose.hip, d: pose.facing, bellyAlpha: bellyAlpha)
            drawFlyFace(pose)
            if wearingHeadphones {
                drawHeadphones(in: fullInk, head: pose.head, facing: pose.facing, rear: max(0, -pose.front), tilt: 0)
            }
            if depthAmt < 0.55 && pose.front > 0 {
                fullInk.saveGState()
                fullInk.setAlpha(1 - depthAmt / 0.55)
                drawLimb(in: fullInk, root: farLeg.root, angle: farLeg.angle, reflected: farLeg.reflected, arm: false, depth: 0)
                drawDumbbell(in: fullInk, pose: pose, side: farSide)
                drawLimb(in: fullInk, root: farArm.root, angle: farArm.angle, reflected: farArm.reflected, arm: true, depth: 0)
                fullInk.restoreGState()
            }
            drawLimb(in: fullInk, root: nearLeg.root, angle: nearLeg.angle, reflected: nearLeg.reflected, arm: false, depth: 0)
            drawDumbbell(in: fullInk, pose: pose, side: nearSide)
            drawLimb(in: fullInk, root: nearArm.root, angle: nearArm.angle, reflected: nearArm.reflected, arm: true, depth: 0)
        }
    }

    private func drawTorso(in ctx: CGContext, head: CGPoint, hip: CGPoint, d: CGFloat, bellyAlpha: CGFloat, bellyPush: CGFloat = 0) {
        let body = CGMutablePath()
        body.move(to: CGPoint(x: head.x, y: head.y - 44))
        for side: CGFloat in [1, -1] {
            let crown = CGPoint(x: head.x, y: head.y - 44)
            let cheek = CGPoint(x: head.x + 43 * side, y: head.y + 3)
            let flank = CGPoint(x: hip.x + (64 + bellyPush * 5.5) * side + 3 * d, y: hip.y - 34)
            let base = CGPoint(x: hip.x, y: hip.y + 17)
            let brow = CGPoint(x: head.x + 28 * side, y: crown.y)
            let temple = CGPoint(x: cheek.x - 2 * side, y: head.y - 25)
            let chin = CGPoint(x: cheek.x - side * max(0, side * d) * 13, y: head.y + 26)
            let chest = CGPoint(x: flank.x, y: hip.y - 70)
            let thigh = CGPoint(x: flank.x, y: hip.y + 9)
            let bottom = CGPoint(x: hip.x + 31 * side, y: base.y)
            if side > 0 {
                body.addCurve(to: cheek, control1: brow, control2: temple)
                body.addCurve(to: flank, control1: chin, control2: chest)
                body.addCurve(to: base, control1: thigh, control2: bottom)
            } else {
                body.addCurve(to: flank, control1: bottom, control2: thigh)
                body.addCurve(to: cheek, control1: chest, control2: chin)
                body.addCurve(to: crown, control1: temple, control2: brow)
            }
        }
        ctx.saveGState()
        ctx.addPath(body)
        ctx.clip()
        for (dx, dy, tint) in [(0.0, 0.0, 0x985719), (2.0, -3.0, 0xd18d26),
                               (6.0, -7.0, 0xeaa435), (11.0, -12.0, 0xf9be46)] {
            ctx.saveGState()
            ctx.translateBy(x: dx * d, y: dy)
            color(in: ctx, tint)
            ctx.addPath(body)
            ctx.fillPath()
            ctx.restoreGState()
        }
        oval(in: ctx, head.x, head.y, 41, 41, 0xf9be46)
        if bellyAlpha > 0.01 {
            oval(in: ctx, hip.x + 43 * d, hip.y - 38 - bellyPush * 3, 35 + bellyPush * 5.2, 38 + bellyPush * 3.8, 0xffdbab, alpha: bellyAlpha)
        }
        ctx.restoreGState()
    }

    /// Draws the signature coral-orange & cream headphones matching MusicHeadView (#FAE9CE band, #FF9863 earcups, #573529 outline).
    func drawHeadphones(in ctx: CGContext, head: CGPoint, facing: CGFloat, rear: CGFloat, tilt: CGFloat) {
        ctx.saveGState()
        ctx.translateBy(x: head.x, y: head.y)
        ctx.rotate(by: tilt)
        let profile = abs(facing)
        let dir: CGFloat = facing >= 0 ? 1 : -1

        func strokeArc(_ path: CGPath, width: CGFloat, hex: Int, alpha: CGFloat = 1) {
            ctx.setStrokeColor(red: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                               blue: CGFloat(hex & 255) / 255, alpha: alpha)
            ctx.setLineWidth(width)
            ctx.setLineCap(.round)
            ctx.addPath(path)
            ctx.strokePath()
        }
        func drawCup(cx: CGFloat, cy: CGFloat, w: CGFloat, h: CGFloat) {
            let rect = CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h)
            color(in: ctx, 0x573529)
            ctx.addPath(CGPath(roundedRect: rect.insetBy(dx: -3, dy: -3), cornerWidth: w * 0.45, cornerHeight: w * 0.45, transform: nil))
            ctx.fillPath()
            color(in: ctx, 0xFF9863)
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: w * 0.4, cornerHeight: w * 0.4, transform: nil))
            ctx.fillPath()
            color(in: ctx, 0xFFC6A0)
            ctx.fill(CGRect(x: rect.minX + 3, y: rect.minY + 5, width: max(3, w * 0.24), height: max(6, h * 0.44)))
        }

        if profile > 0.65 && rear < 0.35 {
            // Side profile (e.g., seated/walking left or right): single prominent near earcup + curving over-crown headband
            let earX = -dir * 16 * profile
            let earY: CGFloat = -11
            let band = CGMutablePath()
            band.move(to: CGPoint(x: earX, y: earY - 4))
            band.addCurve(to: CGPoint(x: dir * 6, y: -47),
                          control1: CGPoint(x: earX - dir * 8, y: -36),
                          control2: CGPoint(x: -dir * 10, y: -51))
            band.addCurve(to: CGPoint(x: dir * 15, y: -44),
                          control1: CGPoint(x: dir * 10, y: -47),
                          control2: CGPoint(x: dir * 13, y: -45))
            strokeArc(band, width: 11, hex: 0x573529)
            strokeArc(band, width: 6.2, hex: 0xFAE9CE)
            drawCup(cx: earX, cy: earY, w: 22, h: 30)
        } else {
            // Front, 3/4, or back view: full over-head arch + both earcups scaled cleanly by perspective
            let span: CGFloat = 43 - 12 * profile
            let earY: CGFloat = -8
            let band = CGMutablePath()
            band.move(to: CGPoint(x: -span, y: earY))
            band.addCurve(to: CGPoint(x: span, y: earY),
                          control1: CGPoint(x: -span - 2, y: -62),
                          control2: CGPoint(x: span + 2, y: -62))
            strokeArc(band, width: 10.5, hex: 0x573529)
            strokeArc(band, width: 6.0, hex: 0xFAE9CE)
            let cupW: CGFloat = 15 + 6 * profile
            let cupH: CGFloat = 28
            for s: CGFloat in [-1, 1] {
                let cx = s * span - facing * 8
                drawCup(cx: cx, cy: earY, w: cupW, h: cupH)
            }
        }
        ctx.restoreGState()
    }

    private func drawWaterFace(_ pose: WaterBreak) {
        let d = pose.facing
        let head = pose.head
        let side: CGFloat = d < 0 ? -1 : 1
        let profile = abs(d)
        if profile > 0.86 {
            ink.saveGState()
            ink.setAlpha(min(1, (profile - 0.86) / 0.14))
            ink.translateBy(x: head.x, y: head.y)
            ink.scaleBy(x: side, y: 1)
            ink.translateBy(x: -329, y: -79)
            ink.clip(to: [CGRect(x: 311, y: 34, width: 68, height: 6),
                          CGRect(x: 275, y: 40, width: 104, height: 51)])
            stamp(in: ink)
            ink.restoreGState()
            if profile >= 1 { return }
        }
        ink.saveGState()
        defer { ink.restoreGState() }
        ink.setAlpha(min(1, (1 - profile) / 0.14))
        for near in [true, false] {
            let size = near ? 1 : min(1, (0.6 - profile) / 0.44)
            if size < 0.1 { continue }
            let offset = near ? 17 - 40 * pow(1 - profile, 2) : 23 + 30 * profile
            let x = head.x + side * offset
            oval(in: ink, x, head.y - 17, 15 * size, 15, 0x819c39)
            oval(in: ink, x + 2 * d, head.y - 17, 8 * size, 9, 0x302012)
            oval(in: ink, x + 2 * d, head.y - 20, 2 * size, 2, 0xeac987)
        }
        let mouth = pose.mouth
        oval(in: ink, mouth.x - 6 * d, mouth.y, 9, 7, 0xf9be46)
        line(in: ink, CGPoint(x: mouth.x - 6 * d - 7, y: mouth.y),
             CGPoint(x: mouth.x - 6 * d + 7, y: mouth.y), width: 3, color: 0x663a13)
    }

    private func drawFlyFace(_ pose: DumbbellFly) {
        guard pose.front > -0.20 else { return }
        let faceVisibility = min(1, (pose.front + 0.20) / 0.30)
        let d = pose.facing
        let f = pose.front
        let head = pose.head
        let side: CGFloat = d < 0 ? -1 : 1
        let profile = abs(d)

        if profile > 0.86 {
            fullInk.saveGState()
            fullInk.setAlpha(min(1, (profile - 0.86) / 0.14) * faceVisibility)
            fullInk.translateBy(x: head.x, y: head.y)
            fullInk.scaleBy(x: side, y: 1)
            fullInk.translateBy(x: -329, y: -79)
            fullInk.clip(to: [CGRect(x: 311, y: 34, width: 68, height: 6),
                              CGRect(x: 275, y: 40, width: 104, height: 51)])
            stamp(in: fullInk)
            fullInk.restoreGState()
            if profile >= 1 { return }
        }

        fullInk.saveGState()
        defer { fullInk.restoreGState() }
        fullInk.setAlpha(min(1, (1 - profile) / 0.14) * faceVisibility)
        let fly = pose.flyState
        let fat = fly.fatigue

        for near in [true, false] {
            let size = near ? 1 : min(1, (0.6 - profile) / 0.44)
            if size < 0.1 { continue }
            let offset = near ? 17 - 40 * pow(1 - profile, 2) : 23 + 30 * profile
            let x = head.x + side * offset
            let eyeSign: CGFloat = x < head.x ? -1 : 1
            oval(in: fullInk, x, head.y - 17, 15 * size, 15, 0x819c39)
            oval(in: fullInk, x + 2 * d, head.y - 17 + 1.2 * fat, 8 * size, 9 * (1 - 0.22 * fat), 0x302012)
            oval(in: fullInk, x + 2 * d, head.y - 20 + 1.2 * fat, 2 * size, 2, 0xeac987)

            // Front-layer fatigue overlay: heavy drooping eyelid + gently furrowed strain brow
            if fat > 0.12 && f > 0.5 {
                let lidDrop = 4 + 9.5 * fat
                fullInk.saveGState()
                fullInk.clip(to: CGRect(x: x - 16 * size, y: head.y - 34, width: 32 * size, height: lidDrop + 2))
                oval(in: fullInk, x, head.y - 17, 16 * size, 16, 0xf9be46)
                fullInk.restoreGState()
                let lidY = head.y - 32 + lidDrop
                line(in: fullInk,
                     CGPoint(x: x - 12 * eyeSign * size, y: lidY - 2.5 * fat),
                     CGPoint(x: x + 12 * eyeSign * size, y: lidY + 2.5 * fat),
                     width: 2.6, color: 0x663a13, alpha: min(1, (fat - 0.12) / 0.35))
            }
        }

        // Mild workout cheek blush
        if fat > 0.15 && f > 0.5 {
            let blushA = min(1, (fat - 0.15) / 0.85) * 0.44
            oval(in: fullInk, head.x - 29, head.y + 1, 7.5, 4.5, 0xef6c48, alpha: blushA)
            oval(in: fullInk, head.x + 29, head.y + 1, 7.5, 4.5, 0xef6c48, alpha: blushA)
        }

        // Expressive fatigue mouth (neutral -> strained wave -> Rep 2 clenched wave -> exhale sigh)
        let mouth = pose.mouth
        oval(in: fullInk, mouth.x - 6 * d, mouth.y, 10, 7, 0xf9be46)
        if fly.exhale > 0.2 && f > 0.5 {
            let r = 3.5 + 2.2 * fly.exhale
            oval(in: fullInk, mouth.x, mouth.y + 1, r, r * 0.85, 0x663a13)
            oval(in: fullInk, mouth.x, mouth.y + 1, r * 0.55, r * 0.45, 0xd86b4f)
        } else if fat > 0.65 && f > 0.5 {
            let wave = CGMutablePath()
            wave.move(to: CGPoint(x: mouth.x - 9, y: mouth.y + 1.5))
            wave.addCurve(to: CGPoint(x: mouth.x, y: mouth.y - 1.5),
                          control1: CGPoint(x: mouth.x - 6, y: mouth.y - 2.5),
                          control2: CGPoint(x: mouth.x - 3, y: mouth.y + 2.0))
            wave.addCurve(to: CGPoint(x: mouth.x + 9, y: mouth.y + 1.5),
                          control1: CGPoint(x: mouth.x + 3, y: mouth.y + 2.0),
                          control2: CGPoint(x: mouth.x + 6, y: mouth.y - 2.5))
            fullInk.setStrokeColor(red: 0x66 / 255.0, green: 0x3a / 255.0, blue: 0x13 / 255.0, alpha: 1)
            fullInk.setLineWidth(3)
            fullInk.addPath(wave)
            fullInk.strokePath()
        } else if fat > 0.20 && f > 0.5 {
            let wave = CGMutablePath()
            wave.move(to: CGPoint(x: mouth.x - 8, y: mouth.y + 1))
            wave.addQuadCurve(to: CGPoint(x: mouth.x + 8, y: mouth.y + 1),
                              control: CGPoint(x: mouth.x, y: mouth.y - 2.5 * fat))
            fullInk.setStrokeColor(red: 0x66 / 255.0, green: 0x3a / 255.0, blue: 0x13 / 255.0, alpha: 1)
            fullInk.setLineWidth(3)
            fullInk.addPath(wave)
            fullInk.strokePath()
        } else {
            line(in: fullInk, CGPoint(x: mouth.x - 6 * d - 7, y: mouth.y),
                 CGPoint(x: mouth.x - 6 * d + 7, y: mouth.y), width: 3, color: 0x663a13)
        }

        // Glossy curved sweat drops during Rep 2 exertion
        for drop in pose.sweatDrops {
            let sx = head.x + drop.offset.x
            let sy = head.y + drop.offset.y
            let r = 4.6 * drop.scale
            let path = CGMutablePath()
            path.move(to: CGPoint(x: sx, y: sy - r * 1.48))
            path.addQuadCurve(to: CGPoint(x: sx + r, y: sy + r * 0.35),
                              control: CGPoint(x: sx + r * 0.9, y: sy - r * 0.3))
            path.addArc(center: CGPoint(x: sx, y: sy + r * 0.35), radius: r,
                        startAngle: 0, endAngle: .pi, clockwise: false)
            path.addQuadCurve(to: CGPoint(x: sx, y: sy - r * 1.48),
                              control: CGPoint(x: sx - r * 0.9, y: sy - r * 0.3))
            path.closeSubpath()
            color(in: fullInk, 0x5eb8df, alpha: drop.alpha * 0.96)
            fullInk.addPath(path)
            fullInk.fillPath()
            fullInk.setStrokeColor(red: 0x2e / 255.0, green: 0x74 / 255.0, blue: 0x96 / 255.0, alpha: drop.alpha * 0.72)
            fullInk.setLineWidth(1.5)
            fullInk.addPath(path)
            fullInk.strokePath()
            oval(in: fullInk, sx - r * 0.30, sy + r * 0.12, r * 0.32, r * 0.44, 0xf2fdff, alpha: drop.alpha)
        }
    }

    // MARK: - Head-Side Speech Bubble (Crisp Retina Points)

    private func drawSpeechBubble(text: String, alpha: CGFloat, scale: CGFloat,
                                  pose: DumbbellFly, in layout: StudyRoomLayout,
                                  bounds: CGRect, cameraHeight: CGFloat) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        let headPt = layout.fullRoomPoint(pose.head)
        let headTopY = layout.fullRoomPoint(CGPoint(x: pose.head.x, y: pose.head.y - 44)).y

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10.5, weight: .semibold),
            .foregroundColor: NSColor.hex(0x3E2D20, alpha: alpha)
        ]
        let nsText = text as NSString
        let textSize = nsText.size(withAttributes: attrs)
        let padX: CGFloat = 9.5
        let padY: CGFloat = 4.5
        let bw = textSize.width + padX * 2
        let bh = textSize.height + padY * 2

        let anchorX = headPt.x + 12
        let anchorY = headTopY - 6
        let bx = min(bounds.width - bw - 14, max(14, anchorX - bw * 0.22))
        let by = max(cameraHeight + 8, anchorY - bh - 12)
        let rect = CGRect(x: bx, y: by, width: bw, height: bh)
        let tailBaseX = max(rect.minX + 12, min(rect.maxX - 16, anchorX + 3))

        cg.saveGState()
        cg.setShouldAntialias(true)
        cg.translateBy(x: anchorX, y: anchorY)
        cg.scaleBy(x: scale, y: scale)
        cg.translateBy(x: -anchorX, y: -anchorY)

        let pill = NSBezierPath(roundedRect: rect, xRadius: bh * 0.46, yRadius: bh * 0.46)
        cg.saveGState()
        cg.setShadow(offset: CGSize(width: 0, height: -1.5), blur: 4,
                     color: NSColor.black.withAlphaComponent(0.14 * alpha).cgColor)
        NSColor.hex(0xFFFDF7, alpha: 0.96 * alpha).setFill()
        pill.fill()
        cg.restoreGState()

        let tail = NSBezierPath()
        tail.move(to: CGPoint(x: tailBaseX - 4.2, y: rect.maxY - 1.2))
        tail.line(to: CGPoint(x: anchorX - 1.5, y: anchorY))
        tail.line(to: CGPoint(x: tailBaseX + 4.2, y: rect.maxY - 1.2))
        tail.close()
        NSColor.hex(0xFFFDF7, alpha: 0.96 * alpha).setFill()
        tail.fill()

        NSColor.hex(0x8F6B4A, alpha: 0.62 * alpha).setStroke()
        pill.lineWidth = 1.15
        pill.stroke()

        let tailEdge = NSBezierPath()
        tailEdge.move(to: CGPoint(x: tailBaseX - 4.2, y: rect.maxY - 0.3))
        tailEdge.line(to: CGPoint(x: anchorX - 1.5, y: anchorY))
        tailEdge.line(to: CGPoint(x: tailBaseX + 4.2, y: rect.maxY - 0.3))
        tailEdge.lineWidth = 1.15
        tailEdge.stroke()

        // Seam cover between pill bottom border and pointer triangle
        NSColor.hex(0xFFFDF7, alpha: 0.96 * alpha).setFill()
        CGRect(x: tailBaseX - 3.6, y: rect.maxY - 2.2, width: 7.2, height: 2.8).fill()

        nsText.draw(at: CGPoint(x: rect.minX + padX, y: rect.minY + padY - 0.5), withAttributes: attrs)
        cg.restoreGState()
    }

    // MARK: - Drawing Primitives

    private func color(in ctx: CGContext, _ hex: Int, alpha: CGFloat = 1) {
        ctx.setFillColor(red: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                         blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }

    private func oval(in ctx: CGContext, _ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat,
                      _ hex: Int, alpha: CGFloat = 1) {
        color(in: ctx, hex, alpha: alpha)
        ctx.fillEllipse(in: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2))
    }

    private func line(in ctx: CGContext, _ a: CGPoint, _ b: CGPoint, width: CGFloat,
                      color: Int, alpha: CGFloat = 1) {
        ctx.setStrokeColor(red: CGFloat(color >> 16) / 255, green: CGFloat((color >> 8) & 255) / 255,
                           blue: CGFloat(color & 255) / 255, alpha: alpha)
        ctx.setLineWidth(width)
        ctx.beginPath()
        ctx.move(to: a)
        ctx.addLine(to: b)
        ctx.strokePath()
    }

    // MARK: - WaterBreak Props

    private func drawWater(_ action: WaterBreak) {
        let tap = WaterBreak.tap
        if action.stream > 0 {
            let end = CGPoint(x: tap.x, y: tap.y + 25 * action.stream)
            line(in: ink, tap, end, width: 7, color: 0x409bc3)
            line(in: ink, tap, end, width: 3, color: 0xbcf5ff)
            if action.stream > 0.95 {
                for i in 0..<3 {
                    let p = (action.time * 4 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                    let x = tap.x + (i == 0 ? -1 : 1) * (5 + 10 * p)
                    oval(in: ink, x, 198 - sin(.pi * p) * 9, 2, 3, 0xb2efff)
                }
            }
        }
        if !action.lifting { drawGlass(rim: action.rim, tilt: 0, water: action.waterLevel) }
    }

    private func drawGlass(rim: CGPoint, tilt: CGFloat, water: CGFloat) {
        ink.saveGState()
        ink.translateBy(x: rim.x, y: rim.y)
        ink.rotate(by: tilt)
        let glass = CGMutablePath()
        glass.move(to: CGPoint(x: -18, y: 0))
        glass.addLine(to: CGPoint(x: -14, y: 33))
        glass.addLine(to: CGPoint(x: 14, y: 33))
        glass.addLine(to: CGPoint(x: 18, y: 0))
        glass.closeSubpath()
        ink.addPath(glass)
        ink.clip()
        color(in: ink, 0x446e83)
        ink.fill(CGRect(x: -19, y: 0, width: 38, height: 34))
        color(in: ink, 0xd4f0ee)
        ink.fill(CGRect(x: -13, y: 2, width: 26, height: 27))
        if water > 0 {
            ink.saveGState()
            ink.clip(to: CGRect(x: -13, y: 2, width: 26, height: 27))
            ink.translateBy(x: 0, y: 29 - 23 * water)
            ink.rotate(by: -tilt)
            color(in: ink, 0x48aaca)
            ink.fill(CGRect(x: -40, y: 0, width: 80, height: 55))
            ink.restoreGState()
        }
        color(in: ink, 0xfcffef)
        ink.fill(CGRect(x: -10, y: 4, width: 4, height: 15))
        ink.restoreGState()
        let dx = 18 * cos(tilt)
        let dy = 18 * sin(tilt)
        line(in: ink, CGPoint(x: rim.x - dx, y: rim.y - dy), CGPoint(x: rim.x + dx, y: rim.y + dy),
             width: 4, color: 0x40677c)
    }
}
extension FrogPainter {
    func roamingSprite(_ p: WanderPose) -> CGImage {
        ink.clear(Self.surface)
        let a = p.facing
        let depth = abs(a)
        let h = CGPoint(x: 255 + p.lean * 0.28, y: WaterBreak.floorY - 7 - WaterBreak.legLength + p.dip - p.heel)
        let hd = CGPoint(x: h.x + p.lean - 9 * p.up * p.rear, y: h.y - 98 + 3.6 * p.breath - 8 * p.lift - 5 * p.up)
        oval(in: ink, 255, WaterBreak.floorY + 1, 66 - p.heel * 0.6 + p.dip * 0.25, 8, 0x3c2416, alpha: 0.23)
        func leg(_ i: Int) {
            let s = i == 0 ? -1.0 : 1.0
            let x = 255 + s * (3 + 18 * (1 - depth))
            let footOffset = p.feet[i] != 0 ? p.feet[i] : (p.bellyPush > 0 || p.dip > 8 ? p.dip * 0.22 * s : 0)
            let clamped = max(-WaterBreak.legLength * 0.9, min(WaterBreak.legLength * 0.9, footOffset))
            let angle = acos(clamped / WaterBreak.legLength)
            let y = WaterBreak.floorY - 7 - p.rise[i] - sin(angle) * WaterBreak.legLength
            drawLimb(
                in: ink, root: CGPoint(x: x, y: y - p.heel * 0.14), angle: angle, reflected: s > 0, arm: false,
                depth: i == 0 ? depth : 0)
        }
        func arm(_ i: Int) {
            let s = i == 0 ? -1.0 : 1.0
            let visor = i == 0 ? p.shadeEyes : 0.0
            var ax = h.x + s * (48 - 24 * depth) + p.lean * 0.38 + 6 * visor
            var ay = h.y - 60 + 1.6 * p.breath - 8 * p.lift - 8 * visor
            let rest = 0.18 + 0.035 * p.breath + 0.20 * p.rear
            let delta = rest * (1 - depth) + (p.bellyPush > 0.01 ? 2.38 : 2.49) * p.lift
            let restAngle = Double.pi / 2 - s * delta + depth * (0.16 - s * 0.48 * p.armSwing) + p.stretchSway * 1.4
            var angle = restAngle + (4.42 - restAngle) * visor
            var reflected = s > 0
            if i == 1 && p.coverMouth > 0.01 {
                let w = CGFloat(p.coverMouth)
                let mouthWorld = CGPoint(x: hd.x + CGFloat(41 * a + 6), y: hd.y + CGFloat(7 - 4 * p.up))
                let shTarget = CGPoint(x: h.x + 36, y: h.y - 54)
                ax += (shTarget.x - ax) * w
                ay += (shTarget.y - ay) * w
                let aim = Double(atan2(mouthWorld.y - ay, mouthWorld.x - ax)) + 0.05 * sin(p.breath * 2)
                angle += (aim - angle) * p.coverMouth
                if p.coverMouth > 0.45 { reflected = false }
            }
            if i == 0 && p.rubEye > 0.01 {
                let w = CGFloat(p.rubEye)
                let eyeTarget = CGPoint(x: hd.x + CGFloat(-16 + 4.0 * cos(p.rubPhase)), y: hd.y + CGFloat(-14 + 3.2 * sin(p.rubPhase)))
                let shTarget = CGPoint(x: h.x - 36, y: h.y - 58)
                ax += (shTarget.x - ax) * w
                ay += (shTarget.y - ay) * w
                let aim = Double(atan2(eyeTarget.y - ay, eyeTarget.x - ax))
                angle += (aim - angle) * p.rubEye
                if p.rubEye > 0.45 { reflected = true }
            }
            drawLimb(
                in: ink, root: CGPoint(x: ax, y: ay), angle: angle, reflected: reflected, arm: true,
                depth: i == 0 ? depth : 0)
        }
        leg(0)
        if depth > 0.48 { arm(0) }
        leg(1)
        drawTorso(in: ink, head: hd, hip: h, d: a, bellyAlpha: 1 - easeSeat(0, 0.55, p.rear), bellyPush: CGFloat(p.bellyPush))
        if p.rear > 0.22 {
            oval(in: ink, hd.x - 12, hd.y - 32, 13, 3.6, 0xffda7c, alpha: 0.68 * p.rear)
            let m = easeSeat(0.22, 0.98, p.rear)
            for (x, y, r) in [(-19.0, -62.0, 5.0), (-8.0, -73.0, 3.0), (2.0, -61.0, 4.2)] {
                oval(in: ink, h.x + x + 37 * p.facing, h.y + y, r, r * 0.84, 0xdc9326, alpha: 0.56 * m)
            }
        }
        if p.rear < 0.8 {
            ink.saveGState()
            ink.translateBy(x: hd.x, y: hd.y)
            ink.rotate(by: p.tilt)
            let roll = easeSeat(0, 0.8, p.rear)
            let d = a - 0.54 * roll
            let pupil = 1 - p.blink
            for s in [-1.0, 1.0] {
                let k = s < 0 ? 1 - easeSeat(0.32, 0.84, depth) : 1 - easeSeat(0.08, 0.65, p.rear)
                if k < 0.05 { continue }
                let x = s * 21 * (1 - 0.44 * depth) + d * 29
                let y = -16.0 - 7 * p.up
                if p.happyEyes > 0.72 {
                    oval(in: ink, x, y, 14 * k, 12.5, 0x799b32, alpha: 0.72)
                    let arc = CGMutablePath()
                    arc.move(to: CGPoint(x: x - 10 * k, y: y + 2))
                    arc.addQuadCurve(to: CGPoint(x: x + 10 * k, y: y + 2), control: CGPoint(x: x, y: y - 7))
                    ink.setStrokeColor(red: 0x56 / 255.0, green: 0x33 / 255.0, blue: 0x12 / 255.0, alpha: 1)
                    ink.setLineWidth(3.6)
                    ink.addPath(arc)
                    ink.strokePath()
                } else if pupil > 0.19 {
                    oval(in: ink, x, y, 15 * k, 15 * pupil, 0x799b32)
                    oval(in: ink, x, y - 1, 13.5 * k, 12 * pupil, 0x8cae43)
                    let vx = x + (2 * d + p.gaze * 4.6) * k
                    let vy = y - 2 * p.up + p.gazeY * 4.0
                    oval(in: ink, vx, vy, 8.1 * k, 9.4 * pupil, 0x302012)
                    oval(in: ink, vx - 2 * k, vy - 3, 2.2 * k, 2.4 * pupil, 0xffedb6)
                    if p.sleepyLid > 0.08 {
                        let lidDrop = 3 + 17 * p.sleepyLid
                        ink.saveGState()
                        ink.clip(to: CGRect(x: x - 16 * k, y: y - 17, width: 32 * k, height: lidDrop))
                        oval(in: ink, x, y, 16 * k, 16, 0xf9be46)
                        ink.restoreGState()
                        line(in: ink, CGPoint(x: x - 11.5 * k, y: y - 17 + lidDrop),
                             CGPoint(x: x + 11.5 * k, y: y - 17 + lidDrop), width: 2.8,
                             color: 0x654016, alpha: min(1, p.sleepyLid * 1.8))
                    }
                } else {
                    if p.sleepyLid > 0.05 || p.mouthOpen > 0.1 {
                        oval(in: ink, x, y, 13.5 * k, 11.5, 0x799b32, alpha: 0.62)
                    }
                    line(
                        in: ink, CGPoint(x: x - 10 * k, y: y + 1), CGPoint(x: x + 10 * k, y: y + 1), width: 4,
                        color: 0x654016)
                }
                if depth < 0.72 { oval(in: ink, x + s * 6, y + 18, 6, 2.7, 0xf49352, alpha: 0.58 + 0.25 * p.blush) }
                if p.tearAlpha > 0.05 && s > 0 {
                    oval(in: ink, x + 9 * k, y + 9, 3.2, 3.8, 0x7ad0f0, alpha: p.tearAlpha)
                    oval(in: ink, x + 8.2 * k, y + 8, 1.2, 1.5, 0xf5feff, alpha: p.tearAlpha)
                }
            }
            if p.rear < 0.46 {
                let mx = 41 * d
                let my = 7 - 9 * depth - 4 * p.up
                oval(in: ink, mx, my, 10, 6.5, 0xf9be46)
                if p.mouthOpen > 0.14 {
                    let rx = 4.5 + 8.5 * p.mouthOpen
                    let ry = 4.0 + 11.0 * p.mouthOpen
                    oval(in: ink, mx, my + 3 * p.mouthOpen, rx, ry, 0x5c2c12)
                    oval(in: ink, mx, my + 5.5 * p.mouthOpen, rx * 0.62, ry * 0.56, 0xeb7b68)
                } else if p.smile > 0.15 {
                    let sm = CGMutablePath()
                    sm.move(to: CGPoint(x: mx - 9, y: my - 0.5))
                    sm.addQuadCurve(to: CGPoint(x: mx + 9, y: my - 0.5), control: CGPoint(x: mx, y: my + 6.5 * p.smile))
                    ink.setStrokeColor(red: 0x66 / 255.0, green: 0x3a / 255.0, blue: 0x13 / 255.0, alpha: 1)
                    ink.setLineWidth(3.2)
                    ink.addPath(sm)
                    ink.strokePath()
                } else {
                    line(in: ink, CGPoint(x: mx - 8, y: my), CGPoint(x: mx + 8, y: my), width: 3.1, color: 0x663a13)
                    line(
                        in: ink, CGPoint(x: mx + 8, y: my), CGPoint(x: mx + 10, y: my - 2), width: 2.8, color: 0x663a13
                    )
                }
            }
            ink.restoreGState()
        }
        if wearingHeadphones {
            drawHeadphones(in: ink, head: hd, facing: CGFloat(a), rear: CGFloat(p.rear), tilt: CGFloat(p.tilt))
        }
        if depth <= 0.48 { arm(0) }

        arm(1)
        return ink.makeImage()!.cropping(to: CGRect(x: 125, y: 24, width: 260, height: 312))!
    }
}
