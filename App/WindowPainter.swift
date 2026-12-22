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
}
