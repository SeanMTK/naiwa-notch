import AppKit

struct WindowGeometry {
    let center: CGPoint
    let unit: CGFloat
    var frame: CGRect {
        CGRect(x: center.x - 26 * unit, y: center.y - 16.5 * unit, width: 52 * unit, height: 33 * unit)
    }

    init(layout: StudyRoomLayout, cameraHeight: CGFloat) {
        let space = layout.scene.minY - cameraHeight
        unit = min(layout.scene.width / 246, space / 36)
        center = CGPoint(x: layout.left.minX + layout.left.width * 0.36, y: cameraHeight + space * 0.46)
    }
}

/// All artwork behind the wooden frame uses a 40 x 22 pixel canvas.
@MainActor
final class WindowPainter {
    private(set) var scene = WindowScene(light: .day, sky: .clear)
    private(set) var previous: WindowScene?
    private var transitionStart: TimeInterval = 0
    private var timer: Timer?
    private var visible = false
    private(set) var reduced = false
    private(set) var time: Double = 0
    private(set) var mix: CGFloat = 1
    var onFrame: ((_ wholeRoom: Bool) -> Void)?
    var isAnimating: Bool { timer?.isValid == true }

    func setScene(_ next: WindowScene) {
        guard scene != next else { return }
        previous = visible && !reduced ? scene : nil
        transitionStart = ProcessInfo.processInfo.systemUptime
        mix = previous == nil ? 1 : 0
        scene = next
        restart()
        onFrame?(true)
    }

    func setVisible(_ visible: Bool, reduced: Bool) {
        guard visible != self.visible || reduced != self.reduced else { return }
        self.visible = visible
        self.reduced = reduced
        previous = nil
        mix = 1
        time = reduced ? 0 : ProcessInfo.processInfo.systemUptime
        restart()
        if visible { onFrame?(true) }
    }

    private func restart() {
        timer?.invalidate()
        timer = nil
        guard visible && !reduced else { return }
        let interval: Double
        if previous != nil { interval = 1.0 / 24 }
        else {
            switch scene.sky {
            case .rain, .storm: interval = 1.0 / 12
            case .snow: interval = 1.0 / 8
            default: interval = scene.light == .night ? 0.25 : 0.5
            }
        }
        let next = Timer(timeInterval: interval, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                self.time = ProcessInfo.processInfo.systemUptime
                let transitioning = self.previous != nil
                if transitioning {
                    let x = min(1, (self.time - self.transitionStart) / 1.8)
                    self.mix = x * x * (3 - 2 * x)
                    if x >= 1 {
                        self.previous = nil
                        self.restart()
                    }
                }
                self.onFrame?(transitioning)
            }
        }
        timer = next
        RunLoop.main.add(next, forMode: .common)
    }

    func drawWindow(_ geometry: WindowGeometry, in cg: CGContext) {
        cg.saveGState()
        cg.translateBy(x: geometry.frame.minX, y: geometry.frame.minY)
        cg.scaleBy(x: geometry.unit, y: geometry.unit)
        cg.translateBy(x: 6, y: 4)
        cg.setShouldAntialias(false)
        cg.clip(to: CGRect(x: 0, y: 0, width: 40, height: 22))
        if let previous { paintSky(previous, in: cg) }
        if mix < 1 {
            cg.setAlpha(mix)
            cg.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        paintSky(scene, in: cg)
        if mix < 1 { cg.endTransparencyLayer() }
        cg.restoreGState()
        RoomDecor.window.draw(at: geometry.center, unit: geometry.unit)
    }

    private func paintSky(_ scene: WindowScene, in cg: CGContext) {
        let night = scene.light == .night
        let twilight = scene.light == .dawn || scene.light == .dusk
        let rain = scene.sky == .rain || scene.sky == .storm
        let snow = scene.sky == .snow
        let overcast = scene.sky != .clear
        func color(_ value: Int, _ opacity: CGFloat = 1) {
            cg.setFillColor(red: CGFloat(value >> 16) / 255, green: CGFloat(value >> 8 & 255) / 255,
                            blue: CGFloat(value & 255) / 255, alpha: opacity)
        }
        func block(_ x: Int, _ y: Int, _ w: Int, _ h: Int) {
            cg.fill(CGRect(x: x, y: y, width: w, height: h))
        }
        let tones: [Int]
        if night { tones = [0x1D2953, 0x334271, 0x53588A, 0x3B486F, 0x253957, 0x162943] }
        else if rain { tones = [0x637C93, 0x8599A8, 0xA2B7BE, 0x67898C, 0x466867, 0x2D514E] }
        else if snow { tones = [0xA6BACB, 0xC0D0DD, 0xD8E5EA, 0x9EB9C4, 0x7797A1, 0x476675] }
        else if twilight { tones = [0xD48692, 0xF5A589, 0xFFCF87, 0xBC8485, 0x80647A, 0x50445D] }
        else if overcast { tones = [0x9BB8CB, 0xB9CFDC, 0xD7E0E2, 0x86A7A3, 0x64887D, 0x426861] }
        else { tones = [0x78BFEB, 0x92D1EB, 0xBCE8E4, 0x81B8AF, 0x739B64, 0x416958] }
        color(tones[0]); block(0, 0, 40, 22)
        color(tones[1]); block(0, 7, 40, 15)
        color(tones[2]); block(0, 12, 40, 10)
        if night {
            for i in 0..<16 {
                color(0xFFF3CC, 0.65 + 0.3 * sin(time * 1.4 + Double(i * 7)))
                block((i * 13 + 4) % 40, (i * 3 + i * i + 1) % 11, 1, 1)
            }
            color(0xFFEDBC)
            for (i, line) in ["..###..",".###...","###....","###....","####..#",".#####.","..###.."].enumerated() {
                for (x, c) in line.enumerated() where c == "#" { block(27 + x, 1 + i, 1, 1) }
            }
        } else if !overcast {
            let x = scene.light == .dawn ? 5 : 26, y = twilight ? 8 : 2
            color(0xFFF3AB, 0.48)
            block(x - 1, y, 9, 7); block(x, y - 1, 7, 9)
            color(twilight ? 0xFFF2B4 : 0xFFDB68)
            for (i, w) in [3,5,7,7,7,5,3].enumerated() { block(x + (7 - w) / 2, y + i, w, 1) }
        }
        if !night || overcast {
            for i in 0..<(overcast ? 4 : 2) {
                let x = (Int(time * (i.isMultiple(of: 2) ? 0.85 : 0.52)) + 16 + i * 17) % 58 - 17
                let y = overcast ? 4 + (i % 3) * 3 : 8 + i * 4
                color(night ? 0x39466B : rain ? 0x97A9B7 : overcast ? 0xE1E7EA : 0xFFF7E5)
                block(x, y, 14, 2); block(x + 2, y - 2, 9, 2); block(x + 5, y - 3, 4, 1)
                if overcast { block(x - 3, y + 1, 20, 2) }
                color(night ? 0x30395D : rain ? 0x788F9F : overcast ? 0xC9D6DD : 0xECF4E8)
                block(x + 1, y + 1, 13, 1)
            }
        }
        for x in 0..<40 {
            let far = 14 + Int((sin(Double(x) * 0.27) * 2).rounded())
            let near = 17 + Int((cos(Double(x) * 0.32) * 1.5).rounded())
            color(tones[3]); block(x, far, 1, 22 - far)
            color(tones[4]); block(x, near, 1, 22 - near)
            if snow { color(0xE8F3F9); block(x, near, 1, 1) }
            color(tones[5]); block(x, 19 + (x * 17 % 7) / 3, 1, 3)
        }
        if rain || snow {
            for i in 0..<26 {
                let speed = (snow ? 2.8 : 18.0) + Double(i % 3) * (snow ? 0.7 : 3.0)
                let y = (i * 11 + Int(time * speed)) % 25 - 2
                let drift = snow ? Int(sin(time + Double(i)) * 2) : -y / 3
                let x = (i * 17 + 44 + drift) % 40
                color(0xF7FDFF, snow ? 0.98 : 0.69)
                block(x, y, 1, snow ? 1 : 2)
                if rain { block(x - 1, y + 2, 1, 1) }
                if snow && i % 7 == 0 { block(x - 1, y, 3, 1); block(x, y - 1, 1, 3) }
            }
            if snow { color(0xF0F7FA); block(0, 21, 40, 1); block(2, 20, 7, 1); block(32, 20, 8, 1) }
            if scene.sky == .storm && !reduced {
                let phase = time.truncatingRemainder(dividingBy: 13)
                if phase < 0.5 { color(0xEAF0FF, 0.14 * sin(phase * 2 * .pi)); block(0, 0, 40, 14) }
            }
        }
    }

    func drawLight(in bounds: CGRect, layout: StudyRoomLayout, pane: CGRect, context cg: CGContext, dark: Bool = false) {
        cg.saveGState()
        if let previous { light(previous, strength: (1 - mix) * (dark ? 0.42 : 1), bounds: bounds, layout: layout, window: pane, cg: cg) }
        light(scene, strength: mix * (dark ? 0.42 : 1), bounds: bounds, layout: layout, window: pane, cg: cg)
        cg.restoreGState()
    }

    private func light(_ scene: WindowScene, strength: CGFloat, bounds: CGRect, layout: StudyRoomLayout,
                       window: CGRect, cg: CGContext) {
        let night = scene.light == .night
        let rain = scene.sky == .rain || scene.sky == .storm
        let tint: (Int, CGFloat)
        if night { tint = (0x12244E, 0.30) }
        else if rain { tint = (0x25465A, 0.22) }
        else if scene.sky == .snow { tint = (0x527696, 0.14) }
        else if scene.light == .dawn || scene.light == .dusk { tint = (0xF1A03D, 0.13) }
        else if scene.sky == .cloud { tint = (0x445970, 0.085) }
        else { tint = (0, 0) }
        if tint.1 > 0 {
            NSColor.hex(tint.0, alpha: tint.1 * strength).setFill()
            bounds.fill()
        }
        if scene.light == .day && scene.sky == .clear {
            cg.saveGState()
            let path = NSBezierPath()
            for i in 0...1 {
                let x = window.minX + window.width * (0.12 + CGFloat(i) * 0.42)
                let y = window.maxY - 8
                let dx = window.width * 1.12
                let w = window.width * 0.34
                path.move(to: CGPoint(x: x, y: y))
                path.line(to: CGPoint(x: x + w, y: y))
                path.line(to: CGPoint(x: x + dx + w, y: bounds.maxY - 5))
                path.line(to: CGPoint(x: x + dx, y: bounds.maxY - 5))
                path.close()
            }
            path.addClip()
            NSGradient(starting: .hex(0xFFE3A0, alpha: 0.23 * strength), ending: .hex(0xFFF5B9, alpha: 0.04 * strength))?
                .draw(in: bounds, angle: 90)
            cg.restoreGState()
        }
        if night || rain {
            let center = layout.roomRect(CGRect(x: 542, y: 96, width: 1, height: 1)).origin
            let radius = layout.scale * 230
            NSGradient(starting: .hex(0xFFF3C2, alpha: (night ? 0.44 : 0.28) * strength),
                       ending: .hex(0xFFE6AA, alpha: 0))?
                .draw(fromCenter: center, radius: 0, toCenter: center, radius: radius, options: [])
        }
    }

    static func lampLevel(for scene: WindowScene) -> CGFloat {
        if scene.light == .night { return 1.0 }
        if scene.sky == .rain || scene.sky == .storm { return 0.78 }
        if scene.light == .dawn || scene.light == .dusk { return 0.58 }
        if scene.sky == .snow { return 0.45 }
        return 0
    }

    var lampIntensity: CGFloat {
        let cur = Self.lampLevel(for: scene)
        guard let previous else { return cur }
        return Self.lampLevel(for: previous) * (1 - mix) + cur * mix
    }

    /// Draws the desk lamp fixture on the rear desk behind the keyboard without moving any existing furniture.
    func drawDeskLamp(in ctx: CGContext, layout: StudyRoomLayout, dark: Bool) {
        let intensity = lampIntensity
        ctx.saveGState()
        ctx.translateBy(x: layout.right.minX, y: layout.right.minY)
        ctx.scaleBy(x: layout.scale, y: layout.scale)

        func fill(_ hex: Int, alpha: CGFloat = 1) {
            ctx.setFillColor(NSColor.hex(hex, alpha: alpha).cgColor)
        }
        func stroke(_ hex: Int, width: CGFloat, alpha: CGFloat = 1) {
            ctx.setStrokeColor(NSColor.hex(hex, alpha: alpha).cgColor)
            ctx.setLineWidth(width)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
        }

        if dark {
            ctx.setShouldAntialias(true)
            let baseX: CGFloat = 532
            let deskY: CGFloat = 148
            if intensity > 0.01 {
                let wallGlow = CGGradient(
                    colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                    colors: [NSColor.hex(0xFFC86B, alpha: 0.34 * intensity).cgColor,
                             NSColor.hex(0xFFB347, alpha: 0.11 * intensity).cgColor,
                             NSColor.hex(0xFFB347, alpha: 0).cgColor] as CFArray,
                    locations: [0, 0.45, 1]
                )!
                ctx.drawRadialGradient(wallGlow,
                                       startCenter: CGPoint(x: baseX - 10, y: deskY - 62), startRadius: 4,
                                       endCenter: CGPoint(x: baseX - 10, y: deskY - 62), endRadius: 92,
                                       options: [])
            }
            fill(0x131214)
            ctx.addPath(CGPath(roundedRect: CGRect(x: baseX - 17, y: deskY - 6, width: 34, height: 8), cornerWidth: 3, cornerHeight: 3, transform: nil))
            ctx.fillPath()
            fill(0xC9975E)
            ctx.fill(CGRect(x: baseX - 14, y: deskY - 6, width: 28, height: 2))

            let stem = CGMutablePath()
            stem.move(to: CGPoint(x: baseX + 4, y: deskY - 6))
            stem.addCurve(to: CGPoint(x: baseX - 6, y: deskY - 76),
                          control1: CGPoint(x: baseX + 8, y: deskY - 38),
                          control2: CGPoint(x: baseX + 5, y: deskY - 72))
            stroke(0x6E4E30, width: 5.5); ctx.addPath(stem); ctx.strokePath()
            stroke(0xE0B375, width: 2.8); ctx.addPath(stem); ctx.strokePath()

            let shadeCX = baseX - 10, shadeY = deskY - 72
            if intensity > 0.01 {
                fill(0xFFF3C8, alpha: 0.85 * intensity)
                ctx.fillEllipse(in: CGRect(x: shadeCX - 22, y: shadeY + 7, width: 44, height: 11))
            } else {
                fill(0x3D352E)
                ctx.fillEllipse(in: CGRect(x: shadeCX - 21, y: shadeY + 8, width: 42, height: 9))
            }
            let dome = CGMutablePath()
            dome.move(to: CGPoint(x: shadeCX - 24, y: shadeY + 12))
            dome.addCurve(to: CGPoint(x: shadeCX + 24, y: shadeY + 12),
                          control1: CGPoint(x: shadeCX - 23, y: shadeY - 12),
                          control2: CGPoint(x: shadeCX + 23, y: shadeY - 12))
            dome.closeSubpath()
            ctx.saveGState()
            ctx.addPath(dome)
            ctx.clip()
            let capGrad = CGGradient(
                colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                colors: [NSColor.hex(0x4B3D34).cgColor, NSColor.hex(0x231E1C).cgColor, NSColor.hex(0x161414).cgColor] as CFArray,
                locations: [0, 0.55, 1]
            )!
            ctx.drawLinearGradient(capGrad,
                                   start: CGPoint(x: shadeCX - 20, y: shadeY - 8),
                                   end: CGPoint(x: shadeCX + 20, y: shadeY + 14), options: [])
            fill(0xD9A86C, alpha: 0.88)
            ctx.fill(CGRect(x: shadeCX - 24, y: shadeY + 10, width: 48, height: 2.2))
            ctx.restoreGState()
            fill(0xE8BD7C)
            ctx.fillEllipse(in: CGRect(x: shadeCX - 4, y: shadeY - 9, width: 8, height: 6))
        } else {
            ctx.setShouldAntialias(false)
            let baseX: CGFloat = 534
            let deskY: CGFloat = 148
            if intensity > 0.01 {
                ctx.saveGState()
                ctx.setShouldAntialias(true)
                let wallGlow = CGGradient(
                    colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                    colors: [NSColor.hex(0xFFE08C, alpha: 0.36 * intensity).cgColor,
                             NSColor.hex(0xFFD06A, alpha: 0.12 * intensity).cgColor,
                             NSColor.hex(0xFFD06A, alpha: 0).cgColor] as CFArray,
                    locations: [0, 0.48, 1]
                )!
                ctx.drawRadialGradient(wallGlow,
                                       startCenter: CGPoint(x: baseX - 10, y: deskY - 60), startRadius: 4,
                                       endCenter: CGPoint(x: baseX - 10, y: deskY - 60), endRadius: 88,
                                       options: [])
                ctx.restoreGState()
            }
            fill(0x4F3523); ctx.fill(CGRect(x: baseX - 17, y: deskY - 8, width: 34, height: 10))
            fill(0xC99058); ctx.fill(CGRect(x: baseX - 14, y: deskY - 6, width: 28, height: 6))
            fill(0xE7B983); ctx.fill(CGRect(x: baseX - 12, y: deskY - 6, width: 16, height: 3))

            let neck = CGMutablePath()
            neck.move(to: CGPoint(x: baseX + 2, y: deskY - 8))
            neck.addLine(to: CGPoint(x: baseX + 10, y: deskY - 46))
            neck.addLine(to: CGPoint(x: baseX - 6, y: deskY - 75))
            stroke(0x3B3028, width: 6.0); ctx.addPath(neck); ctx.strokePath()
            stroke(0x6D5C4F, width: 2.0); ctx.addPath(neck); ctx.strokePath()
            fill(0xD9A45B); ctx.fill(CGRect(x: baseX + 7, y: deskY - 49, width: 6, height: 6))

            let sx = baseX - 12, sy = deskY - 74
            let shadePoly = CGMutablePath()
            shadePoly.move(to: CGPoint(x: sx - 11, y: sy - 2))
            shadePoly.addLine(to: CGPoint(x: sx + 13, y: sy - 2))
            shadePoly.addLine(to: CGPoint(x: sx + 22, y: sy + 20))
            shadePoly.addLine(to: CGPoint(x: sx - 22, y: sy + 20))
            shadePoly.closeSubpath()

            fill(intensity > 0.05 ? 0xFFF7CE : 0xD8D0C2)
            ctx.fillEllipse(in: CGRect(x: sx - 16, y: sy + 15, width: 32, height: 9))
            ctx.saveGState()
            ctx.addPath(shadePoly)
            ctx.clip()
            fill(intensity > 0.05 ? 0xFFF2BE : 0xF5EFE2)
            ctx.fill(CGRect(x: sx - 24, y: sy - 4, width: 48, height: 14))
            fill(intensity > 0.05 ? 0xF8D378 : 0xE3D9C6)
            ctx.fill(CGRect(x: sx - 24, y: sy + 10, width: 48, height: 14))
            ctx.restoreGState()
            stroke(0x4F3523, width: 3.2); ctx.addPath(shadePoly); ctx.strokePath()
        }
        ctx.restoreGState()
    }

    /// Draws the localized warm yellow desk lamp cone & glow over the desk, keyboard, and near frog.
    func drawDeskLampGlow(in ctx: CGContext, layout: StudyRoomLayout, dark: Bool) {
        let intensity = lampIntensity
        guard intensity > 0.01 else { return }
        ctx.saveGState()
        ctx.translateBy(x: layout.right.minX, y: layout.right.minY)
        ctx.scaleBy(x: layout.scale, y: layout.scale)
        ctx.setShouldAntialias(true)

        let bulb = CGPoint(x: 522, y: 92)
        let deskHit = CGPoint(x: 504, y: 158)

        let cone = CGMutablePath()
        cone.move(to: CGPoint(x: bulb.x - 18, y: bulb.y))
        cone.addLine(to: CGPoint(x: bulb.x + 18, y: bulb.y))
        cone.addLine(to: CGPoint(x: bulb.x + 115, y: 215))
        cone.addLine(to: CGPoint(x: bulb.x - 160, y: 215))
        cone.closeSubpath()
        ctx.saveGState()
        ctx.addPath(cone)
        ctx.clip()
        let coneAlpha: CGFloat = (dark ? 0.34 : 0.28) * intensity
        let coneGrad = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
            colors: [NSColor.hex(0xFFE799, alpha: coneAlpha).cgColor,
                     NSColor.hex(0xFFD266, alpha: coneAlpha * 0.42).cgColor,
                     NSColor.hex(0xFFBE44, alpha: 0).cgColor] as CFArray,
            locations: [0, 0.52, 1]
        )!
        ctx.drawLinearGradient(coneGrad, start: bulb, end: CGPoint(x: bulb.x - 18, y: 218), options: [])
        ctx.restoreGState()

        ctx.saveGState()
        ctx.translateBy(x: deskHit.x - 22, y: deskHit.y - 6)
        ctx.scaleBy(x: 1.45, y: 0.78)
        let poolAlpha: CGFloat = (dark ? 0.30 : 0.24) * intensity
        let poolGrad = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
            colors: [NSColor.hex(0xFFDF85, alpha: poolAlpha).cgColor,
                     NSColor.hex(0xFFC95C, alpha: poolAlpha * 0.38).cgColor,
                     NSColor.hex(0xFFC95C, alpha: 0).cgColor] as CFArray,
            locations: [0, 0.55, 1]
        )!
        ctx.drawRadialGradient(poolGrad, startCenter: .zero, startRadius: 6, endCenter: .zero, endRadius: 155, options: [])
        ctx.restoreGState()

        let coreGrad = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
            colors: [NSColor.hex(0xFFFBE0, alpha: 0.55 * intensity).cgColor,
                     NSColor.hex(0xFFE38A, alpha: 0.16 * intensity).cgColor,
                     NSColor.hex(0xFFE38A, alpha: 0).cgColor] as CFArray,
            locations: [0, 0.45, 1]
        )!
        ctx.drawRadialGradient(coreGrad, startCenter: bulb, startRadius: 2, endCenter: bulb, endRadius: 48, options: [])
        ctx.restoreGState()
    }
}

#if WINDOWS_ART
extension WindowPainter {
    func exportTime(_ t: Double) { time = t }
}
#endif
