import AppKit
import ImageIO

struct RoomArtwork {
    enum LoadingError: Error { case invalidImage(String) }

    let bedAndRack: NSImage
    let walkway: NSImage
    let deskAndCooler: NSImage
    let emptyChair: NSImage
    let seatedFrog: CGImage
    let dumbbell: CGImage
    let emptyDumbbellRack: NSImage
    let bedSheetBase: NSImage
    let blanketForeground: CGImage
    let wall: NSImage
    let wallAndBaseboard: NSImage
    let floorboard: NSImage
    let head: NSImage
    let fullFrog: NSImage

    init(bundle: Bundle) throws {
        self = try Self.init(studyRoom: bundle.url(forResource: "StudyRoom", withExtension: "png"),
                             frog: bundle.url(forResource: "Frog", withExtension: "png"))
    }

    init(studyRoom: URL?, frog: URL?) throws {
        let room = try Self.load(studyRoom, named: "StudyRoom")
        let frogImage = try Self.load(frog, named: "Frog")
        bedAndRack = try Self.crop(room, to: CGRect(x: 42, y: 65, width: 786, height: 280))
        walkway = try Self.crop(room, to: CGRect(x: 828, y: 65, width: 572, height: 280))
        deskAndCooler = try Self.crop(room, to: CGRect(x: 1400, y: 65, width: 730, height: 280))
        emptyChair = try Self.crop(room, to: WaterBreak.chairPatch.offsetBy(dx: 1400, dy: 417))
        seatedFrog = try Self.isolateFrog(in: room)
        dumbbell = try Self.isolateDumbbell(in: room)
        emptyDumbbellRack = try Self.buildEmptyDumbbellRack(in: room)
        let bedLayers = try Self.extractBedLayers(in: room)
        bedSheetBase = bedLayers.base
        blanketForeground = bedLayers.blanket
        wall = try Self.crop(room, to: CGRect(x: 840, y: 66, width: 540, height: 220))
        wallAndBaseboard = try Self.crop(room, to: CGRect(x: 895, y: 65, width: 100, height: 280))
        floorboard = try Self.crop(room, to: CGRect(x: 873, y: 301, width: 135, height: 20))
        head = try Self.frogHead(from: frogImage)
        fullFrog = try Self.extractFullFrog(from: frogImage)
    }

    private static func load(_ url: URL?, named name: String) throws -> CGImage {
        guard let url, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw LoadingError.invalidImage(name)
        }
        return image
    }

    private static func crop(_ image: CGImage, to rect: CGRect) throws -> NSImage {
        guard let cropped = image.cropping(to: rect) else {
            throw LoadingError.invalidImage("StudyRoom")
        }
        return NSImage(cgImage: cropped, size: rect.size)
    }

    private static func isolateFrog(in room: CGImage) throws -> CGImage {
        let rect = WaterBreak.sprite.offsetBy(dx: 1400, dy: 65)
        let width = Int(rect.width)
        let height = Int(rect.height)
        guard let crop = room.cropping(to: rect),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: room.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else {
            throw LoadingError.invalidImage("StudyRoom")
        }
        context.draw(crop, in: CGRect(origin: .zero, size: rect.size))
        var pending = [0]
        while let index = pending.popLast() {
            let offset = index * 4
            guard pixels[offset + 3] > 0 else { continue }
            let red = Int(pixels[offset])
            let green = Int(pixels[offset + 1])
            let blue = Int(pixels[offset + 2])
            if red > green + 6 && red > blue + 12 { continue }
            for channel in 0..<4 { pixels[offset + channel] = 0 }
            if index % width > 0 { pending.append(index - 1) }
            if index % width < width - 1 { pending.append(index + 1) }
            if index >= width { pending.append(index - width) }
            if index < width * (height - 1) { pending.append(index + width) }
        }
        guard let frog = context.makeImage() else { throw LoadingError.invalidImage("StudyRoom") }
        return frog
    }

    private static func isolateDumbbell(in room: CGImage) throws -> CGImage {
        let rect = DumbbellFly.rightDumbbellRect.offsetBy(dx: 42, dy: 65)
        let width = Int(rect.width)
        let height = Int(rect.height)
        guard let crop = room.cropping(to: rect),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else {
            throw LoadingError.invalidImage("StudyRoom")
        }
        context.draw(crop, in: CGRect(origin: .zero, size: rect.size))
        var visited = [Bool](repeating: false, count: width * height)
        var stack: [Int] = []
        for x in 0..<width {
            stack.append(x)
            stack.append((height - 1) * width + x)
        }
        for y in 0..<height {
            stack.append(y * width)
            stack.append(y * width + width - 1)
        }
        while let idx = stack.popLast() {
            if visited[idx] { continue }
            visited[idx] = true
            let off = idx * 4
            let r = Int(pixels[off]), g = Int(pixels[off + 1]), b = Int(pixels[off + 2])
            let isNeutralDarkGray = r < 118 && g < 118 && b < 118 && (max(r, g, b) - min(r, g, b) < 22)
            if isNeutralDarkGray { continue }
            for c in 0..<4 { pixels[off + c] = 0 }
            let x = idx % width, y = idx / width
            if x > 0 { stack.append(idx - 1) }
            if x < width - 1 { stack.append(idx + 1) }
            if y > 0 { stack.append(idx - width) }
            if y < height - 1 { stack.append(idx + width) }
        }
        // Clear enclosed wall & wooden shelf pixels under the handle bar and outer edge flecks.
        for y in 0..<height {
            for x in 0..<width {
                let off = (y * width + x) * 4
                guard pixels[off + 3] > 0 else { continue }
                let r = Int(pixels[off]), g = Int(pixels[off + 1]), b = Int(pixels[off + 2])
                if (g > r + 10 && b > r) || (r > b + 20) || x <= 1 || x >= width - 2 {
                    for c in 0..<4 { pixels[off + c] = 0 }
                }
            }
        }
        guard let image = context.makeImage() else { throw LoadingError.invalidImage("StudyRoom") }
        return image
    }

    private static func buildEmptyDumbbellRack(in room: CGImage) throws -> NSImage {
        let patchRect = DumbbellFly.emptyRackPatchRect
        let width = Int(patchRect.width)
        let height = Int(patchRect.height)
        let sampleRect = CGRect(x: 42 + 643, y: 65 + Int(patchRect.minY), width: 6, height: height)
        let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let sampleCrop = room.cropping(to: sampleRect),
              let sampleCtx = CGContext(data: nil, width: 6, height: height, bitsPerComponent: 8,
                                        bytesPerRow: 24, space: srgb,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let samplePixels = sampleCtx.data?.assumingMemoryBound(to: UInt8.self),
              let outCtx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                     bytesPerRow: width * 4, space: srgb,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let outPixels = outCtx.data?.assumingMemoryBound(to: UInt8.self) else {
            throw LoadingError.invalidImage("StudyRoom")
        }
        sampleCtx.draw(sampleCrop, in: CGRect(x: 0, y: 0, width: 6, height: height))
        for y in 0..<height {
            var sr = 0, sg = 0, sb = 0
            for sx in 0..<6 {
                let o = (y * 6 + sx) * 4
                sr += Int(samplePixels[o])
                sg += Int(samplePixels[o + 1])
                sb += Int(samplePixels[o + 2])
            }
            let r = UInt8(sr / 6), g = UInt8(sg / 6), b = UInt8(sb / 6)
            for x in 0..<width {
                let o = (y * width + x) * 4
                outPixels[o] = r
                outPixels[o + 1] = g
                outPixels[o + 2] = b
                outPixels[o + 3] = 255
            }
        }
        guard let patch = outCtx.makeImage() else { throw LoadingError.invalidImage("StudyRoom") }
        return NSImage(cgImage: patch, size: patchRect.size)
    }

    private static func extractBedLayers(in room: CGImage) throws -> (base: NSImage, blanket: CGImage) {
        let br = BedtimeSleep.bedPatchRect
        let width = Int(br.width)
        let height = Int(br.height)
        let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let origRect = br.offsetBy(dx: 42, dy: 65)
        let sampleRect = CGRect(x: 42 + 140, y: 65 + Int(br.minY), width: 6, height: height)

        guard let origCrop = room.cropping(to: origRect),
              let sampleCrop = room.cropping(to: sampleRect),
              let origCtx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: srgb,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let opx = origCtx.data?.assumingMemoryBound(to: UInt8.self),
              let sampleCtx = CGContext(data: nil, width: 6, height: height, bitsPerComponent: 8,
                                        bytesPerRow: 24, space: srgb,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let spx = sampleCtx.data?.assumingMemoryBound(to: UInt8.self),
              let baseCtx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: srgb,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let bpx = baseCtx.data?.assumingMemoryBound(to: UInt8.self),
              let blankCtx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                       bytesPerRow: width * 4, space: srgb,
                                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let kpx = blankCtx.data?.assumingMemoryBound(to: UInt8.self) else {
            throw LoadingError.invalidImage("StudyRoom")
        }

        origCtx.draw(origCrop, in: CGRect(x: 0, y: 0, width: width, height: height))
        sampleCtx.draw(sampleCrop, in: CGRect(x: 0, y: 0, width: 6, height: height))

        for y in 0..<height {
            let worldY = Int(br.minY) + y
            var sr = 0, sg = 0, sb = 0
            for sx in 0..<6 {
                let so = (y * 6 + sx) * 4
                sr += Int(spx[so])
                sg += Int(spx[so + 1])
                sb += Int(spx[so + 2])
            }
            let mr = UInt8(sr / 6), mg = UInt8(sg / 6), mb = UInt8(sb / 6)

            for x in 0..<width {
                let worldX = Int(br.minX) + x
                let o = (y * width + x) * 4
                let r = Int(opx[o]), g = Int(opx[o + 1]), b = Int(opx[o + 2])
                let isWall = (g > r + 20 && g > b + 8 && r > 125)
                let isCreamPillow = (r > 192 && g > 176 && b > 145 && r > b + 15)
                let isWoodRail = (r > b + 24 && worldY >= 205)
                let isBlanket = !isWall && !isCreamPillow && !isWoodRail
                    && worldX >= 190 && worldX <= 478 && worldY >= 144 && worldY <= 215

                if isBlanket {
                    kpx[o] = UInt8(r); kpx[o + 1] = UInt8(g); kpx[o + 2] = UInt8(b); kpx[o + 3] = 255
                } else {
                    kpx[o] = 0; kpx[o + 1] = 0; kpx[o + 2] = 0; kpx[o + 3] = 0
                }

                if !isBlanket {
                    bpx[o] = UInt8(r); bpx[o + 1] = UInt8(g); bpx[o + 2] = UInt8(b); bpx[o + 3] = 255
                } else if worldX >= 474 {
                    if worldY < 176 {
                        bpx[o] = 143; bpx[o + 1] = 174; bpx[o + 2] = 158; bpx[o + 3] = 255
                    } else if worldY < 206 {
                        bpx[o] = 148; bpx[o + 1] = 132; bpx[o + 2] = 112; bpx[o + 3] = 255
                    } else {
                        bpx[o] = 112; bpx[o + 1] = 72; bpx[o + 2] = 43; bpx[o + 3] = 255
                    }
                } else if worldY < 156 {
                    bpx[o] = 143; bpx[o + 1] = 174; bpx[o + 2] = 158; bpx[o + 3] = 255
                } else if worldY < 160 {
                    bpx[o] = 196; bpx[o + 1] = 178; bpx[o + 2] = 152; bpx[o + 3] = 255
                } else if worldY < 178 {
                    let shade = worldX > 456 ? -18 : 0
                    bpx[o] = UInt8(242 + shade); bpx[o + 1] = UInt8(226 + shade); bpx[o + 2] = UInt8(198 + shade); bpx[o + 3] = 255
                } else if worldY < 206 {
                    let shade = worldX > 456 ? -22 : 0
                    bpx[o] = UInt8(max(0, Int(mr) + shade))
                    bpx[o + 1] = UInt8(max(0, Int(mg) + shade))
                    bpx[o + 2] = UInt8(max(0, Int(mb) + shade))
                    bpx[o + 3] = 255
                } else {
                    bpx[o] = mr; bpx[o + 1] = mg; bpx[o + 2] = mb; bpx[o + 3] = 255
                }
            }
        }

        guard let baseImg = baseCtx.makeImage(), let blanketImg = blankCtx.makeImage() else {
            throw LoadingError.invalidImage("StudyRoom")
        }
        return (NSImage(cgImage: baseImg, size: br.size), blanketImg)
    }

    private static func frogHead(from image: CGImage) throws -> NSImage {
        let rect = CGRect(x: 349, y: 182, width: 556, height: 340)
        let width = Int(rect.width)
        let height = Int(rect.height)
        let rowBytes = width * 4
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let crop = image.cropping(to: rect),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: rowBytes, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { throw LoadingError.invalidImage("Frog") }
        context.draw(crop, in: CGRect(origin: .zero, size: rect.size))
        let pixels = data.bindMemory(to: UInt8.self, capacity: rowBytes * height)
        for offset in stride(from: 0, to: rowBytes * height, by: 4) {
            let red = Int(pixels[offset])
            let blue = Int(pixels[offset + 2])
            if blue > 175 && red - blue < 64 {
                for channel in 0..<4 { pixels[offset + channel] = 0 }
            }
        }
        guard let head = context.makeImage() else { throw LoadingError.invalidImage("Frog") }
        return NSImage(cgImage: head, size: rect.size)
    }

    private static func extractFullFrog(from image: CGImage) throws -> NSImage {
        let w = image.width, h = image.height, rowBytes = w * 4
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: rowBytes, space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else { throw LoadingError.invalidImage("Frog") }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let pixels = data.bindMemory(to: UInt8.self, capacity: rowBytes * h)
        var visited = [Bool](repeating: false, count: w * h)
        var stack = [0, w - 1, (h - 1) * w, h * w - 1]
        while let idx = stack.popLast() {
            if visited[idx] { continue }
            visited[idx] = true
            let off = idx * 4
            let r = Int(pixels[off]), g = Int(pixels[off + 1]), b = Int(pixels[off + 2])
            if r > 228 && g > 220 && b > 205 {
                for c in 0..<4 { pixels[off + c] = 0 }
                let x = idx % w, y = idx / w
                if x > 0 { stack.append(idx - 1) }
                if x < w - 1 { stack.append(idx + 1) }
                if y > 0 { stack.append(idx - w) }
                if y < h - 1 { stack.append(idx + w) }
            }
        }
        var minX = w, maxX = 0, minY = h, maxY = 0
        for y in 0..<h {
            for x in 0..<w {
                if pixels[(y * w + x) * 4 + 3] > 0 {
                    minX = min(minX, x); maxX = max(maxX, x)
                    minY = min(minY, y); maxY = max(maxY, y)
                }
            }
        }
        guard let full = ctx.makeImage(), maxX > minX, maxY > minY else {
            throw LoadingError.invalidImage("Frog")
        }
        let rect = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        guard let cropped = full.cropping(to: rect) else { throw LoadingError.invalidImage("Frog") }
        return NSImage(cgImage: cropped, size: rect.size)
    }
}

/// Reserved focus-completion interaction placeholder in the study room.
/// TODO: Replace with custom naifrog celebration animation once the character action frames are designed.
struct FocusCelebrationState {
    static let duration: TimeInterval = 4.2
    let time: TimeInterval
    let label: String

    var progress: CGFloat { CGFloat(min(1, max(0, time / Self.duration))) }
    var alpha: CGFloat {
        if time < 0.35 { return CGFloat(time / 0.35) }
        if time > Self.duration - 0.55 { return CGFloat(max(0, (Self.duration - time) / 0.55)) }
        return 1
    }
}

/// Post-reminder interactive confirmation state: frog glances sideways at the user ("惊鸿一瞥")
/// while displaying a clickable speech bubble ("喝过水了嘛" / "运动好了嘛").
/// The notch remains locked open until the user clicks the bubble to confirm.
struct ReminderConfirmationState {
    static let popDuration: TimeInterval = 0.28
    static let dismissDuration: TimeInterval = 0.28

    let kind: ReminderKind
    let elapsed: TimeInterval
    let dismissElapsed: TimeInterval?

    var isDismissing: Bool { dismissElapsed != nil }
    var isFinished: Bool { (dismissElapsed ?? -1) >= Self.dismissDuration }

    var text: String {
        switch kind {
        case .water: "喝过水了嘛"
        case .exercise: "运动好了嘛"
        }
    }

    var glance: CGFloat {
        let enter = smoothstep(elapsed / 0.24)
        if let dismissElapsed {
            return enter * (1 - smoothstep(dismissElapsed / Self.dismissDuration))
        }
        return enter
    }

    var alpha: CGFloat {
        let enter = min(1, CGFloat(elapsed / 0.14))
        if let dismissElapsed {
            let p = CGFloat(min(1, max(0, dismissElapsed / Self.dismissDuration)))
            return enter * (1 - p * p * (3 - 2 * p))
        }
        return enter
    }

    var scale: CGFloat {
        if let dismissElapsed {
            let p = CGFloat(min(1, max(0, dismissElapsed / Self.dismissDuration)))
            return 1.0 - 0.08 * (p * p * (3 - 2 * p))
        }
        let p = CGFloat(min(1, max(0, elapsed / Self.popDuration)))
        if p < 0.65 {
            let u = p / 0.65
            return 0.45 + 0.63 * (1 - pow(1 - u, 3))
        } else {
            let u = (p - 0.65) / 0.35
            return 1.08 - 0.08 * (u * u * (3 - 2 * u))
        }
    }

    var gentleBob: CGFloat {
        guard !isDismissing else { return 0 }
        return CGFloat(sin(elapsed * 2.8) * 1.4)
    }

    private func smoothstep(_ raw: Double) -> CGFloat {
        let x = CGFloat(min(1, max(0, raw)))
        return x * x * (3 - 2 * x)
    }
}

final class RoomCanvas: FlippedView {
    var onDrink: (() -> Void)?
    var onExercise: (() -> Void)?
    var onBedClick: (() -> Void)?
    var onConfirmReminder: (() -> Void)?
    var metrics: NotchMetrics { didSet { needsLayout = true; needsDisplay = true } }
    var isInteractive: Bool = false {
        didSet {
            coolerButton.isHidden = !isInteractive
            dumbbellRackButton.isHidden = !isInteractive
            bedButton.isHidden = !isInteractive
            updateReminderBubbleButton()
        }
    }
    var waterBreak: WaterBreak? {
        didSet {
            syncInteractionButtons()
            needsDisplay = true
        }
    }
    var dumbbellFly: DumbbellFly? {
        didSet {
            syncInteractionButtons()
            needsDisplay = true
        }
    }
    var bedtimeSleep: BedtimeSleep? {
        didSet {
            syncInteractionButtons()
            needsDisplay = true
        }
    }
    var reminderConfirmation: ReminderConfirmationState? {
        didSet {
            syncInteractionButtons()
            updateReminderBubbleButton()
            needsDisplay = true
        }
    }
    var focusCelebration: FocusCelebrationState? {
        didSet { needsDisplay = true }
    }

    var currentGapUnits: CGFloat { roomLayout.gapUnits }

    private let artwork: RoomArtwork
    private let frog: FrogPainter
    private let coolerButton = ClearActionButton()
    private let dumbbellRackButton = ClearActionButton()
    private let bedButton = ClearActionButton()
    private let reminderBubbleButton = ClearActionButton()
    private var reminderBubbleHovered = false { didSet { needsDisplay = true } }
    private var reminderBubbleTracking: NSTrackingArea?

    init(metrics: NotchMetrics, artwork: RoomArtwork) {
        self.metrics = metrics
        self.artwork = artwork
        self.frog = FrogPainter(sprite: artwork.seatedFrog, dumbbell: artwork.dumbbell,
                                blanket: artwork.blanketForeground)
        super.init(frame: CGRect(origin: .zero, size: metrics.openSize))
        autoresizingMask = [.width, .height]
        coolerButton.setAccessibilityLabel("饮水机，喝水")
        coolerButton.action = #selector(drink)
        coolerButton.target = self
        coolerButton.isHidden = true
        addSubview(coolerButton)

        dumbbellRackButton.setAccessibilityLabel("哑铃架，举哑铃做飞鸟")
        dumbbellRackButton.action = #selector(exercise)
        dumbbellRackButton.target = self
        dumbbellRackButton.isHidden = true
        addSubview(dumbbellRackButton)

        bedButton.setAccessibilityLabel("小床，上床睡觉或唤醒奶蛙")
        bedButton.action = #selector(bedTapped)
        bedButton.target = self
        bedButton.isHidden = true
        addSubview(bedButton)

        reminderBubbleButton.setAccessibilityLabel("确认已完成提醒")
        reminderBubbleButton.action = #selector(confirmReminder)
        reminderBubbleButton.target = self
        reminderBubbleButton.isHidden = true
        addSubview(reminderBubbleButton)
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func syncInteractionButtons() {
        let idle = waterBreak == nil && dumbbellFly == nil && bedtimeSleep == nil && reminderConfirmation == nil
        coolerButton.isEnabled = idle
        dumbbellRackButton.isEnabled = idle
        bedButton.isEnabled = idle || (bedtimeSleep?.stage == .sleepLoop)
    }

    private func updateReminderBubbleButton() {
        let layout = roomLayout
        guard let confirm = reminderConfirmation, !confirm.isDismissing, isInteractive, layout.scene.width > 0 else {
            reminderBubbleButton.isHidden = true
            reminderBubbleButton.isEnabled = false
            if reminderBubbleHovered { reminderBubbleHovered = false }
            return
        }
        let geom = reminderBubbleGeometry(for: confirm, in: layout)
        reminderBubbleButton.frame = geom.rect.insetBy(dx: -4, dy: -4)
        reminderBubbleButton.setAccessibilityLabel("\(confirm.text)，点击确认完成")
        reminderBubbleButton.isHidden = false
        reminderBubbleButton.isEnabled = true
        refreshBubbleTrackingArea(for: reminderBubbleButton.frame)
    }

    private func refreshBubbleTrackingArea(for rect: CGRect) {
        if let existing = reminderBubbleTracking {
            if existing.rect == rect { return }
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(rect: rect, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        reminderBubbleTracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        if reminderConfirmation != nil && !(reminderConfirmation?.isDismissing ?? true) {
            reminderBubbleHovered = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        if reminderBubbleHovered { reminderBubbleHovered = false }
    }

    private var roomLayout: StudyRoomLayout {
        let inset = metrics.look(for: .open).topRadius
        let body = CGRect(x: inset, y: metrics.camera.height, width: max(0, bounds.width - 2 * inset),
                          height: max(0, bounds.height - metrics.camera.height))
        return StudyRoomLayout(in: body)
    }

    override func layout() {
        super.layout()
        coolerButton.frame = roomLayout.cooler
        dumbbellRackButton.frame = roomLayout.dumbbellRack
        bedButton.frame = roomLayout.bed
        updateReminderBubbleButton()
    }

    @objc private func drink() { onDrink?() }
    @objc private func exercise() { onExercise?() }
    @objc private func bedTapped() { onBedClick?() }
    @objc private func confirmReminder() { onConfirmReminder?() }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current else { return }
        let cameraHeight = metrics.camera.height
        let layout = roomLayout
        guard layout.scene.width > 0 else { return }

        context.saveGraphicsState()
        context.imageInterpolation = .none

        draw(artwork.wall, in: bounds)
        let floorY = layout.scene.maxY - 1
        let plankHeight = max(1, (layout.scene.height / 9).rounded())
        for y in stride(from: floorY, to: bounds.maxY, by: plankHeight) {
            draw(artwork.floorboard, in: CGRect(x: 0, y: y, width: bounds.width, height: plankHeight))
        }
        draw(artwork.wallAndBaseboard, in: CGRect(x: 0, y: layout.scene.minY,
                                                width: bounds.width, height: layout.scene.height))
        draw(artwork.bedAndRack, in: layout.left)
        draw(artwork.walkway, in: layout.walkway)
        draw(artwork.deskAndCooler, in: layout.right)

        let wallSpace = layout.scene.minY - cameraHeight
        let unit = min(layout.scene.width / 246, wallSpace / 36)
        if unit >= 1 {
            let wallCenter = cameraHeight + wallSpace * 0.46
            RoomDecor.window.draw(at: CGPoint(x: layout.left.minX + layout.left.width * 0.36, y: wallCenter),
                                  unit: unit)
            RoomDecor.shelf.draw(at: CGPoint(x: layout.right.midX + layout.right.width * 0.14, y: wallCenter),
                                 unit: unit)
        }

        if let sleep = bedtimeSleep {
            if sleep.active > 0 {
                artwork.emptyChair.draw(in: layout.roomRect(BedtimeSleep.chairPatchLocal), from: .zero,
                                        operation: .sourceOver, fraction: sleep.active,
                                        respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
            }
            if sleep.bedLayerActive {
                artwork.bedSheetBase.draw(in: layout.fullRoomRect(BedtimeSleep.bedPatchRect), from: .zero,
                                          operation: .sourceOver, fraction: 1,
                                          respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
            }
            frog.draw(sleep, in: layout)
        } else if let fly = dumbbellFly {
            if fly.active > 0 {
                artwork.emptyChair.draw(in: layout.roomRect(DumbbellFly.chairPatchLocal), from: .zero,
                                        operation: .sourceOver, fraction: fly.active,
                                        respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
            }
            if fly.rackEmpty {
                artwork.emptyDumbbellRack.draw(in: layout.fullRoomRect(DumbbellFly.emptyRackPatchRect), from: .zero,
                                               operation: .sourceOver, fraction: 1,
                                               respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
            }
            frog.draw(fly, in: layout, bounds: bounds, cameraHeight: cameraHeight)
        } else {
            let pose = waterBreak ?? WaterBreak(at: 0)
            if pose.active > 0 {
                artwork.emptyChair.draw(in: layout.roomRect(WaterBreak.chairPatch), from: .zero,
                                        operation: .sourceOver, fraction: pose.active,
                                        respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
            }
            frog.draw(pose, in: layout)
        }

        if let celebration = focusCelebration {
            drawCelebrationPlaceholder(celebration, in: layout)
        }

        if let confirm = reminderConfirmation {
            drawSeatedSideGlance(glance: confirm.glance, in: layout)
            drawReminderConfirmationBubble(confirm, in: layout)
        }

        context.restoreGraphicsState()
    }

    /// Draws the seated frog's sideways back-glance ("惊鸿一瞥") right over the original pixel eye
    /// when awaiting reminder confirmation after returning to the chair.
    private func drawSeatedSideGlance(glance: CGFloat, in layout: StudyRoomLayout) {
        guard glance > 0.01 else { return }
        // Exact seated frog eye pixels in right-section (730 x 280) coordinates:
        // Middle sclera band: x = 330..360 (w=30), y = 54..69 (h=15)
        // Original pupil: x = 340..354 (w=14), y = 54..69 (h=15)
        // Side-glance slides pupil sharply toward the back/left edge (340 -> 330.5), exposing bright pale-green sclera on the right!
        let scleraMid = layout.roomRect(CGRect(x: 330, y: 54, width: 30, height: 15))
        let scleraBright = layout.roomRect(CGRect(x: 344, y: 55, width: 15, height: 13))
        let pupilX: CGFloat = 340 - 9.5 * glance
        let pupilRect = layout.roomRect(CGRect(x: pupilX, y: 54, width: 14, height: 15))
        let catchlight = layout.roomRect(CGRect(x: pupilX + 3, y: 56, width: 3.5, height: 3.5))

        NSColor.hex(0x789A3E, alpha: glance).setFill()
        scleraMid.fill()
        NSColor.hex(0x96B654, alpha: glance * 0.78).setFill()
        scleraBright.fill()
        NSColor.hex(0x28190E, alpha: glance).setFill()
        pupilRect.fill()
        NSColor.hex(0xEAC987, alpha: glance).setFill()
        catchlight.fill()
    }

    private struct BubbleGeometry {
        let rect: CGRect
        let anchor: CGPoint
        let tailBaseX: CGFloat
        let textOrigin: CGPoint
        let checkCenter: CGPoint
        let textAttrs: [NSAttributedString.Key: Any]
    }

    private func reminderBubbleGeometry(for confirm: ReminderConfirmationState, in layout: StudyRoomLayout) -> BubbleGeometry {
        let frogTopLeft = layout.roomRect(CGRect(x: 316, y: 34, width: 1, height: 1)).origin
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10.8, weight: .semibold),
            .foregroundColor: NSColor.hex(0x3B2A1C, alpha: confirm.alpha)
        ]
        let textSize = (confirm.text as NSString).size(withAttributes: attrs)
        let padLeft: CGFloat = 10
        let padRight: CGFloat = 24 // space for subtle confirmation check circle
        let padY: CGFloat = 5.5
        let bw = ceil(textSize.width + padLeft + padRight)
        let bh = ceil(textSize.height + padY * 2)

        // Position in the clean sage-green wall area upper-left of the seated frog (clear of shelf on right & head below)
        let anchor = CGPoint(x: frogTopLeft.x - 2, y: frogTopLeft.y - 2)
        let bx = max(14, min(bounds.width - bw - 14, anchor.x - bw * 0.84))
        let by = max(metrics.camera.height + 8, anchor.y - bh - 12 + confirm.gentleBob)
        let rect = CGRect(x: bx, y: by, width: bw, height: bh)
        let tailBaseX = max(rect.minX + 14, min(rect.maxX - 14, anchor.x - 8))
        let textOrigin = CGPoint(x: rect.minX + padLeft, y: rect.minY + (bh - textSize.height) / 2 - 0.4)
        let checkCenter = CGPoint(x: rect.maxX - 13, y: rect.midY)
        return BubbleGeometry(rect: rect, anchor: anchor, tailBaseX: tailBaseX,
                              textOrigin: textOrigin, checkCenter: checkCenter, textAttrs: attrs)
    }

    private func drawReminderConfirmationBubble(_ confirm: ReminderConfirmationState, in layout: StudyRoomLayout) {
        guard let cg = NSGraphicsContext.current?.cgContext, confirm.alpha > 0.01 else { return }
        let geom = reminderBubbleGeometry(for: confirm, in: layout)
        let alpha = confirm.alpha
        let hovered = reminderBubbleHovered && !confirm.isDismissing

        let fillColor = hovered
            ? NSColor.hex(0xFFF6DF, alpha: 0.98 * alpha)
            : NSColor.hex(0xFFFDF7, alpha: 0.97 * alpha)
        let strokeColor = hovered
            ? NSColor.hex(0xB87A3D, alpha: 0.88 * alpha)
            : NSColor.hex(0x8F6B4A, alpha: 0.65 * alpha)

        cg.saveGState()
        cg.setShouldAntialias(true)
        cg.translateBy(x: geom.anchor.x, y: geom.anchor.y)
        cg.scaleBy(x: confirm.scale, y: confirm.scale)
        cg.translateBy(x: -geom.anchor.x, y: -geom.anchor.y)

        let rect = geom.rect
        let pill = NSBezierPath(roundedRect: rect, xRadius: rect.height * 0.48, yRadius: rect.height * 0.48)

        cg.saveGState()
        cg.setShadow(offset: CGSize(width: 0, height: -1.8), blur: hovered ? 6 : 4.5,
                     color: NSColor.black.withAlphaComponent((hovered ? 0.20 : 0.14) * alpha).cgColor)
        fillColor.setFill()
        pill.fill()
        cg.restoreGState()

        // Cute pointer tail aiming down-right at the seated frog's head
        let tail = NSBezierPath()
        tail.move(to: CGPoint(x: geom.tailBaseX - 4.4, y: rect.maxY - 1.2))
        tail.line(to: geom.anchor)
        tail.line(to: CGPoint(x: geom.tailBaseX + 4.4, y: rect.maxY - 1.2))
        tail.close()
        fillColor.setFill()
        tail.fill()

        strokeColor.setStroke()
        pill.lineWidth = hovered ? 1.45 : 1.15
        pill.stroke()

        let tailEdge = NSBezierPath()
        tailEdge.move(to: CGPoint(x: geom.tailBaseX - 4.4, y: rect.maxY - 0.3))
        tailEdge.line(to: geom.anchor)
        tailEdge.line(to: CGPoint(x: geom.tailBaseX + 4.4, y: rect.maxY - 0.3))
        tailEdge.lineWidth = hovered ? 1.45 : 1.15
        tailEdge.stroke()

        // Seamless join at tail base
        fillColor.setFill()
        CGRect(x: geom.tailBaseX - 3.8, y: rect.maxY - 2.3, width: 7.6, height: 3.0).fill()

        // Bubble prompt text ("喝过水了嘛" / "运动好了嘛")
        (confirm.text as NSString).draw(at: geom.textOrigin, withAttributes: geom.textAttrs)

        // Subtle clickable confirmation checkmark badge on the right side of the bubble
        let accent = confirm.kind.accentColor
        let badgeRadius: CGFloat = 6.2
        let badgeRect = CGRect(x: geom.checkCenter.x - badgeRadius, y: geom.checkCenter.y - badgeRadius,
                               width: badgeRadius * 2, height: badgeRadius * 2)
        accent.withAlphaComponent((hovered ? 0.96 : 0.22) * alpha).setFill()
        NSBezierPath(ovalIn: badgeRect).fill()

        let check = NSBezierPath()
        check.move(to: CGPoint(x: geom.checkCenter.x - 3.0, y: geom.checkCenter.y + 0.2))
        check.line(to: CGPoint(x: geom.checkCenter.x - 0.7, y: geom.checkCenter.y + 2.4))
        check.line(to: CGPoint(x: geom.checkCenter.x + 3.1, y: geom.checkCenter.y - 2.2))
        let checkStroke = hovered
            ? NSColor.hex(0xFFFDF8, alpha: alpha)
            : (accent.blended(withFraction: 0.32, of: .black) ?? accent).withAlphaComponent(alpha)
        checkStroke.setStroke()
        check.lineWidth = 1.45
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        check.stroke()

        cg.restoreGState()
    }

    /// Lightweight reserved feedback shown when Focus completes; easily replaced by full frog animation later.
    private func drawCelebrationPlaceholder(_ celebration: FocusCelebrationState, in layout: StudyRoomLayout) {
        let frogTop = layout.roomRect(CGRect(x: 335, y: 12, width: 1, height: 1)).origin
        let bob = sin(celebration.time * 4.2) * 3.0
        let alpha = celebration.alpha

        // Warm golden pixel sparkles around the seated frog
        let sparkleOffsets: [(CGFloat, CGFloat, Double)] = [
            (-28, -4, 0.0), (26, -10, 0.4), (-16, -24, 0.8), (18, -28, 1.2)
        ]
        for (dx, dy, phase) in sparkleOffsets {
            let pulse = 0.55 + 0.45 * sin(celebration.time * 6.5 + phase * 3.14)
            let sx = frogTop.x + dx
            let sy = frogTop.y + dy - CGFloat(celebration.progress * 8)
            NSColor.hex(0xFCE07E, alpha: alpha * CGFloat(pulse)).setFill()
            CGRect(x: sx - 2, y: sy - 2, width: 4, height: 4).fill()
            NSColor.hex(0xFFF9DE, alpha: alpha * CGFloat(pulse)).setFill()
            CGRect(x: sx - 1, y: sy - 4, width: 2, height: 8).fill()
            CGRect(x: sx - 4, y: sy - 1, width: 8, height: 2).fill()
        }

        // Cozy pill badge floating near the frog
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10.5, weight: .bold),
            .foregroundColor: NSColor.hex(0x36250B, alpha: alpha)
        ]
        let text = celebration.label as NSString
        let size = text.size(withAttributes: attrs)
        let pillW = size.width + 18
        let pillH: CGFloat = 22
        let pillRect = CGRect(x: min(bounds.width - pillW - 18, max(20, frogTop.x - pillW * 0.72)),
                              y: max(metrics.camera.height + 8, frogTop.y - 26 + CGFloat(bob)),
                              width: pillW, height: pillH)
        let pill = NSBezierPath(roundedRect: pillRect, xRadius: 11, yRadius: 11)
        NSColor.hex(0xF8D56B, alpha: alpha * 0.96).setFill()
        pill.fill()
        NSColor.hex(0x8C5838, alpha: alpha * 0.55).setStroke()
        pill.lineWidth = 1.2
        pill.stroke()
        text.draw(at: CGPoint(x: pillRect.minX + 9, y: pillRect.minY + (pillH - size.height) / 2 - 0.5),
                  withAttributes: attrs)
    }

    private func draw(_ image: NSImage, in rect: CGRect) {
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1,
                   respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
    }
}
