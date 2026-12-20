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
    private let dumbbell: CGImage
    private let blanket: CGImage
    private let armMask: CGPath
    private let legMask: CGPath

    init(sprite: CGImage, dumbbell: CGImage, blanket: CGImage) {
        self.sprite = sprite
        self.dumbbell = dumbbell
        self.blanket = blanket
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

    // MARK: - BedtimeSleep Rendering (Bed Layers, Folded Blanket, Expressions & Floating Zzz)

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

        if !pose.frogBehindBlanket {
            // Walking to bed, peeling blanket, hopping off, and smoothing blanket: bed -> frog foreground
            if pose.bedLayerActive { drawDynamicBlanket(pose) }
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
        } else {
            // Sitting on bed, lying down, sleeping, waking: bed base -> frog body -> blanket foreground -> peeking cuff paw
            if pose.active > 0 {
                fullInk.saveGState()
                fullInk.setAlpha(pose.active)
                let minY = Self.fullSurface.minY
                let fullW = Self.fullSurface.width
                if pose.lyingFactor > 0.5 {
                    fullInk.clip(to: CGRect(x: 0, y: minY, width: fullW, height: 207 - minY))
                }
                if pose.blanketMound > 0.6 {
                    let safeDomeY = 148 - (BedtimeSleep.quiltMoundMaxHeightPx * pose.blanketMound + BedtimeSleep.breathLiftPx * pose.sleepBreath)
                    fullInk.clip(to: [
                        CGRect(x: 0, y: minY, width: 214, height: 207 - minY),
                        CGRect(x: 214, y: safeDomeY + 8, width: fullW - 214, height: max(0, 207 - (safeDomeY + 8)))
                    ])
                }
                fullInk.beginTransparencyLayer(auxiliaryInfo: nil)
                drawLimb(in: fullInk, root: farArm.root, angle: farArm.angle, reflected: farArm.reflected, arm: true, depth: depth)
                drawLimb(in: fullInk, root: farLeg.root, angle: farLeg.angle, reflected: farLeg.reflected, arm: false, depth: depth)
                drawSleepTorsoAndFace(pose)
                if depth < 0.55 {
                    fullInk.saveGState()
                    fullInk.setAlpha(1 - depth / 0.55)
                    drawLimb(in: fullInk, root: farLeg.root, angle: farLeg.angle, reflected: farLeg.reflected, arm: false, depth: 0)
                    if !farArm.inFrontOfBlanket {
                        drawLimb(in: fullInk, root: farArm.root, angle: farArm.angle, reflected: farArm.reflected, arm: true, depth: 0)
                    }
                    fullInk.restoreGState()
                }
                drawLimb(in: fullInk, root: nearLeg.root, angle: nearLeg.angle, reflected: nearLeg.reflected, arm: false, depth: 0)
                if !nearArm.inFrontOfBlanket {
                    drawLimb(in: fullInk, root: nearArm.root, angle: nearArm.angle, reflected: nearArm.reflected, arm: true, depth: 0)
                }
                fullInk.endTransparencyLayer()
                fullInk.restoreGState()
            }

            drawDynamicBlanket(pose)

            // Paw resting over blanket cuff or lifting to rub eye on wake-up
            if pose.active > 0 && (armR.inFrontOfBlanket || armL.inFrontOfBlanket) {
                fullInk.saveGState()
                fullInk.setAlpha(pose.active)
                if pose.blanketMound > 0.45 {
                    let minY = Self.fullSurface.minY
                    fullInk.clip(to: CGRect(x: 0, y: minY, width: 218, height: 208 - minY))
                }
                if armL.inFrontOfBlanket {
                    drawLimb(in: fullInk, root: armL.root, angle: armL.angle, reflected: armL.reflected, arm: true, depth: 0)
                }
                if armR.inFrontOfBlanket {
                    drawLimb(in: fullInk, root: armR.root, angle: armR.angle, reflected: armR.reflected, arm: true, depth: 0)
                }
                fullInk.restoreGState()
            }
        }
    }

    private func drawDynamicBlanket(_ pose: BedtimeSleep) {
        let open = pose.blanketOpenProgress
        let br = BedtimeSleep.bedPatchRect
        let mound = pose.blanketMound
        let breathLift = BedtimeSleep.breathLiftPx * pose.sleepBreath
        let creaseX = BedtimeSleep.blanketClosedX + (BedtimeSleep.blanketOpenX - BedtimeSleep.blanketClosedX) * open

        // 1. Cozy quilt mound arching smoothly over the tucked-in sleeping frog (collapses to 0 when bed empty)
        if mound > 0.02 {
            let domeLeft = max(BedtimeSleep.blanketClosedX, creaseX)
            let domeRight: CGFloat = 406
            if domeRight - domeLeft > 42 {
                let domePeakY = 148 - (BedtimeSleep.quiltMoundMaxHeightPx * mound + breathLift)
                let peakX = min(domeRight - 36, max(domeLeft + 34, 256))
                let c1x = domeLeft + 2
                let c2x = max(domeLeft + 12, peakX - 42)
                let c3x = min(domeRight - 20, peakX + 58)
                let c4x = domeRight - 42

                let dome = CGMutablePath()
                dome.move(to: CGPoint(x: domeLeft, y: 175))
                dome.addCurve(to: CGPoint(x: peakX, y: domePeakY),
                              control1: CGPoint(x: c1x, y: domePeakY + 8),
                              control2: CGPoint(x: c2x, y: domePeakY - 2))
                dome.addCurve(to: CGPoint(x: domeRight, y: 148),
                              control1: CGPoint(x: c3x, y: domePeakY + 2),
                              control2: CGPoint(x: c4x, y: 146))
                dome.addLine(to: CGPoint(x: domeRight, y: 184))
                dome.addLine(to: CGPoint(x: domeLeft, y: 184))
                dome.closeSubpath()

                fullInk.saveGState()
                fullInk.addPath(dome)
                fullInk.clip()
                color(in: fullInk, 0x88a5a1)
                fullInk.fill(CGRect(x: domeLeft - 2, y: domePeakY - 6, width: domeRight - domeLeft + 10, height: 110))
                color(in: fullInk, 0x789692)
                fullInk.fill(CGRect(x: domeLeft - 2, y: domePeakY + 34, width: domeRight - domeLeft + 10, height: 70))
                if domeLeft <= 238 {
                    let cuffSeam = CGMutablePath()
                    cuffSeam.move(to: CGPoint(x: 240, y: domePeakY + 2))
                    cuffSeam.addQuadCurve(to: CGPoint(x: 248, y: 178), control: CGPoint(x: 249, y: domePeakY + 42))
                    fullInk.setStrokeColor(red: 0x5c / 255.0, green: 0x79 / 255.0, blue: 0x77 / 255.0, alpha: 0.78 * mound)
                    fullInk.setLineWidth(3.2)
                    fullInk.addPath(cuffSeam)
                    fullInk.strokePath()
                }
                fullInk.restoreGState()

                let topEdge = CGMutablePath()
                topEdge.move(to: CGPoint(x: domeLeft, y: 170))
                topEdge.addCurve(to: CGPoint(x: peakX, y: domePeakY),
                                 control1: CGPoint(x: c1x, y: domePeakY + 8),
                                 control2: CGPoint(x: c2x, y: domePeakY - 2))
                topEdge.addCurve(to: CGPoint(x: domeRight, y: 148),
                                 control1: CGPoint(x: c3x, y: domePeakY + 2),
                                 control2: CGPoint(x: c4x, y: 146))
                fullInk.setStrokeColor(red: 0x4b / 255.0, green: 0x67 / 255.0, blue: 0x67 / 255.0, alpha: mound)
                fullInk.setLineWidth(3.6)
                fullInk.addPath(topEdge)
                fullInk.strokePath()
            }
        }

        // 2. Extracted pixel-art blanket skirt clipped from creaseX to foot of bed (exact 1:1 match at open == 0)
        fullInk.saveGState()
        fullInk.clip(to: CGRect(x: creaseX, y: br.minY - 6, width: br.maxX - creaseX + 4, height: br.height + 10))
        fullInk.saveGState()
        fullInk.translateBy(x: br.minX, y: br.maxY)
        fullInk.scaleBy(x: 1, y: -1)
        fullInk.draw(blanket, in: CGRect(origin: .zero, size: br.size))
        fullInk.restoreGState()
        if mound > 0.15 {
            let blendLeft = max(194, creaseX + 2)
            let blendW = max(0, min(404, br.maxX - 4) - blendLeft)
            if blendW > 2 {
                color(in: fullInk, 0x789692, alpha: mound * 0.94)
                fullInk.fill(CGRect(x: blendLeft, y: 145, width: blendW, height: 34))
                color(in: fullInk, 0x88a5a1, alpha: mound * 0.55)
                fullInk.fill(CGRect(x: blendLeft, y: 145, width: max(0, blendW - 6), height: 14))
                if blendLeft <= 246 {
                    color(in: fullInk, 0x5c7977, alpha: mound * 0.85)
                    fullInk.fill(CGRect(x: 246, y: 146, width: 3.2, height: 36))
                }
                if creaseX <= 193 {
                    color(in: fullInk, 0x4b6767, alpha: mound)
                    fullInk.fill(CGRect(x: 190, y: 158, width: 4, height: 55))
                }
            }
        }
        fullInk.restoreGState()

        // 3. Curved Bezier folded blanket flap with soft light inner lining whenever open > 0.01
        guard open > 0.01 else { return }
        let pull = pose.blanketPullLift
        let flapW = min(open * 116, 94)
        let topY: CGFloat = 148 - 22 * pull
        let frontY: CGFloat = 178 - 10 * pull
        let botY: CGFloat = 213 - 4 * pull
        let rightX = min(474, creaseX + flapW)

        fullInk.saveGState()
        let shadow = CGMutablePath()
        shadow.move(to: CGPoint(x: creaseX + 4, y: topY + 8))
        shadow.addQuadCurve(to: CGPoint(x: rightX + 8, y: frontY + 4),
                            control: CGPoint(x: (creaseX + rightX) / 2, y: topY + 2))
        shadow.addLine(to: CGPoint(x: rightX + 6, y: botY + 2))
        shadow.addQuadCurve(to: CGPoint(x: creaseX - 2, y: botY + 2),
                            control: CGPoint(x: (creaseX + rightX) / 2, y: botY + 4))
        shadow.closeSubpath()
        color(in: fullInk, 0x3a5252, alpha: 0.28 * min(1, open * 2.5))
        fullInk.addPath(shadow)
        fullInk.fillPath()

        let flap = CGMutablePath()
        flap.move(to: CGPoint(x: creaseX, y: 150))
        flap.addCurve(to: CGPoint(x: rightX, y: topY + 4),
                      control1: CGPoint(x: creaseX + flapW * 0.28, y: topY - 12 * pull),
                      control2: CGPoint(x: creaseX + flapW * 0.72, y: topY - 6 * pull))
        flap.addCurve(to: CGPoint(x: rightX - 4, y: botY),
                      control1: CGPoint(x: rightX + 8, y: frontY),
                      control2: CGPoint(x: rightX + 4, y: botY - 8))
        flap.addQuadCurve(to: CGPoint(x: creaseX, y: 213),
                          control: CGPoint(x: creaseX + flapW * 0.48, y: botY + 3))
        flap.addCurve(to: CGPoint(x: creaseX, y: 150),
                      control1: CGPoint(x: creaseX - 10, y: 196),
                      control2: CGPoint(x: creaseX - 9, y: 164))
        flap.closeSubpath()

        fullInk.saveGState()
        fullInk.addPath(flap)
        fullInk.clip()
        color(in: fullInk, 0xdbe7e2)
        fullInk.fill(CGRect(x: creaseX - 14, y: topY - 20, width: flapW + 30, height: 100))
        color(in: fullInk, 0xc3d5cf)
        fullInk.fill(CGRect(x: creaseX - 14, y: frontY, width: flapW + 30, height: 50))
        color(in: fullInk, 0x83a4a0)
        fullInk.fill(CGRect(x: creaseX - 12, y: topY - 10, width: 14, height: 95))
        color(in: fullInk, 0x9cb9b5)
        fullInk.fill(CGRect(x: creaseX - 8, y: topY - 10, width: 6, height: 95))
        fullInk.restoreGState()

        fullInk.setStrokeColor(red: 0x4b / 255.0, green: 0x67 / 255.0, blue: 0x67 / 255.0, alpha: 1)
        fullInk.setLineWidth(3.2)
        fullInk.addPath(flap)
        fullInk.strokePath()
        fullInk.restoreGState()
    }

    private func drawSleepTorsoAndFace(_ pose: BedtimeSleep) {
        let head = pose.uprightHead
        let hip = pose.hip
        let d = pose.facing
        let f = pose.front
        let face = pose.faceState

        fullInk.saveGState()
        fullInk.translateBy(x: hip.x, y: hip.y)
        fullInk.rotate(by: pose.bodyAngle)
        fullInk.translateBy(x: -hip.x, y: -hip.y)

        drawTorso(in: fullInk, head: head, hip: hip, d: d, bellyAlpha: 1)

        let side: CGFloat = d < 0 ? -1 : 1
        let profile = abs(d)
        if profile > 0.86 {
            let alpha = min(1, (profile - 0.86) / 0.14)
            fullInk.saveGState()
            fullInk.setAlpha(alpha)
            fullInk.translateBy(x: head.x, y: head.y)
            fullInk.scaleBy(x: side, y: 1)
            fullInk.translateBy(x: -329, y: -79)
            fullInk.clip(to: [CGRect(x: 311, y: 34, width: 68, height: 6),
                              CGRect(x: 275, y: 40, width: 104, height: 51)])
            stamp(in: fullInk)
            fullInk.restoreGState()
            if face.eyesClosed > 0.15 {
                let lidH = 14 * face.eyesClosed
                color(in: fullInk, 0xf9be46, alpha: alpha)
                fullInk.fill(CGRect(x: head.x + side * 2 - 18, y: head.y - 33, width: 36, height: lidH))
            }
        }

        if profile < 1 {
            fullInk.saveGState()
            fullInk.setAlpha(min(1, (1 - profile) / 0.14))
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
                    oval(in: fullInk, x, head.y - 17, 15 * size, 15, 0x819c39)
                    oval(in: fullInk, x + 2 * d, head.y - 17, 8 * size, 9, 0x302012)
                    oval(in: fullInk, x + 2 * d, head.y - 20, 2 * size, 2, 0xeac987)
                    if face.eyesClosed > 0.08 {
                        let lidDrop = 3 + 22 * face.eyesClosed
                        fullInk.saveGState()
                        fullInk.clip(to: CGRect(x: x - 16 * size, y: head.y - 34, width: 32 * size, height: lidDrop))
                        oval(in: fullInk, x, head.y - 17, 16 * size, 16, 0xf9be46)
                        fullInk.restoreGState()
                        line(in: fullInk,
                             CGPoint(x: x - 12 * size, y: head.y - 34 + lidDrop),
                             CGPoint(x: x + 12 * size, y: head.y - 34 + lidDrop),
                             width: 2.6, color: 0x5c3615, alpha: min(1, face.eyesClosed * 2))
                    }
                }
            }

            if face.blush > 0.05 && f > 0.4 {
                oval(in: fullInk, head.x - 28, head.y + 1, 7.5, 4.5, 0xef7456, alpha: face.blush * 0.75)
                oval(in: fullInk, head.x + 28, head.y + 1, 7.5, 4.5, 0xef7456, alpha: face.blush * 0.75)
            }

            let mouth = CGPoint(x: head.x + d * 47, y: head.y - 3 + max(0, f) * 10)
            oval(in: fullInk, mouth.x - 6 * d, mouth.y, 10, 7, 0xf9be46)
            if face.yawn > 0.15 {
                let r = 3.5 + 5.0 * face.yawn
                oval(in: fullInk, mouth.x - 6 * d, mouth.y + 1, r * 0.85, r, 0x663a13)
                oval(in: fullInk, mouth.x - 6 * d, mouth.y + 2, r * 0.52, r * 0.65, 0xd86b54)
            } else if face.eyesClosed >= 0.85 || face.smile > 0.15 {
                let curveDepth = face.smile > 0.15 ? (5.5 * face.smile) : 3.2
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
        } else if pose.front > 0.35 {
            // Front view (standing lateral raises): dumbbells sandwich cleanly beneath their gripping paws.
            drawLimb(in: fullInk, root: legL.root, angle: legL.angle, reflected: legL.reflected, arm: false, depth: 0)
            drawLimb(in: fullInk, root: legR.root, angle: legR.angle, reflected: legR.reflected, arm: false, depth: 0)
            drawTorso(in: fullInk, head: pose.head, hip: pose.hip, d: pose.facing, bellyAlpha: bellyAlpha)
            drawFlyFace(pose)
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

    private func drawTorso(in ctx: CGContext, head: CGPoint, hip: CGPoint, d: CGFloat, bellyAlpha: CGFloat) {
        let body = CGMutablePath()
        body.move(to: CGPoint(x: head.x, y: head.y - 44))
        for side: CGFloat in [1, -1] {
            let crown = CGPoint(x: head.x, y: head.y - 44)
            let cheek = CGPoint(x: head.x + 43 * side, y: head.y + 3)
            let flank = CGPoint(x: hip.x + 64 * side + 3 * d, y: hip.y - 34)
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
            oval(in: ctx, hip.x + 43 * d, hip.y - 38, 35, 38, 0xffdbab, alpha: bellyAlpha)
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
