import AppKit
import ImageIO

struct RoomArtwork {
    enum LoadingError: Error { case invalidImage(String) }

    static let floorInset: CGFloat = 224

    let bedAndRack: NSImage
    let deskAndCooler: NSImage
    let deskAndEmptyChair: NSImage
    let bedAndEmptyRack: NSImage
    let seatedFrog: CGImage
    let dumbbell: CGImage
    let head: NSImage
    let fullFrog: NSImage

    init(bundle: Bundle) throws {
        self = try Self.init(studyRoom: bundle.url(forResource: "StudyRoom", withExtension: "png"),
                             frog: bundle.url(forResource: "Frog", withExtension: "png"))
    }

    init(studyRoom: URL?, frog: URL?) throws {
        let room = try Self.load(studyRoom, named: "StudyRoom")
        let frogImage = try Self.load(frog, named: "Frog")
        let left = CGRect(x: 42, y: 65, width: 786, height: 280)
        let right = CGRect(x: 1400, y: 65, width: 730, height: 280)
        let chairPatch = WaterBreak.chairPatch
        let rackPatch = DumbbellFly.emptyRackPatchRect
        guard let emptyChair = room.cropping(to: chairPatch.offsetBy(dx: right.minX, dy: 417)),
              let wall = room.cropping(to: CGRect(x: 1087, y: left.minY, width: 1, height: left.height)) else {
            throw LoadingError.invalidImage("StudyRoom")
        }
        bedAndRack = try Self.furniture(room, at: left, wall: wall)
        bedAndEmptyRack = try Self.furniture(room, at: left, wall: wall,
                                           replacing: rackPatch, with: Self.buildEmptyDumbbellRack(in: room))
        deskAndCooler = try Self.furniture(room, at: right, wall: wall)
        deskAndEmptyChair = try Self.furniture(room, at: right, wall: wall,
                                              replacing: chairPatch, with: emptyChair)
        seatedFrog = try Self.isolateFrog(in: room)
        dumbbell = try Self.isolateDumbbell(in: room)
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

    // The source art is flattened. Key out the painted wall above the baseboard and use
    // the original furniture silhouettes below it, where wood and floor share colors.
    private static func furniture(_ room: CGImage, at rect: CGRect, wall: CGImage,
                                  replacing patchRect: CGRect = .zero, with patch: CGImage? = nil) throws -> NSImage {
        let width = Int(rect.width)
        let height = Int(rect.height)
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let alpha = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let crop = room.cropping(to: rect),
              let art = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: width * 4, space: space, bitmapInfo: alpha),
              let reference = CGContext(data: nil, width: 1, height: height, bitsPerComponent: 8,
                                        bytesPerRow: 4, space: space, bitmapInfo: alpha),
              let mask = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                   bytesPerRow: width * 4, space: space, bitmapInfo: alpha),
              let colors = art.data?.assumingMemoryBound(to: UInt8.self),
              let wallColors = reference.data?.assumingMemoryBound(to: UInt8.self),
              let footprints = mask.data?.assumingMemoryBound(to: UInt8.self) else {
            throw LoadingError.invalidImage("StudyRoom")
        }

        art.interpolationQuality = .none
        art.draw(crop, in: CGRect(origin: .zero, size: rect.size))
        if let patch {
            art.draw(patch, in: CGRect(x: patchRect.minX, y: rect.height - patchRect.maxY,
                                       width: patchRect.width, height: patchRect.height))
        }
        reference.draw(wall, in: CGRect(x: 0, y: 0, width: 1, height: height))
        mask.translateBy(x: -rect.minX, y: rect.height + rect.minY)
        mask.scaleBy(x: 1, y: -1)
        mask.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        for outline in furnitureOutlines {
            let path = CGMutablePath()
            path.addLines(between: outline.map { CGPoint(x: $0.0, y: $0.1) })
            path.closeSubpath()
            mask.addPath(path)
            mask.fillPath()
        }

        let sceneX = Int(rect.minX)
        let leftScene = sceneX < 1400
        for y in 0..<height {
            let wallOffset = y * 4
            for x in 0..<width {
                let offset = (y * width + x) * 4
                let sourceX = sceneX + x
                if y >= Int(floorInset) {
                    let coverage: Int
                    if (1677...1812).contains(sourceX) {
                        let r = Int(colors[offset])
                        let g = Int(colors[offset + 1])
                        let b = Int(colors[offset + 2])
                        // The charcoal chair base is distinct from the warm floor in this area.
                        coverage = max(r, g, b) < 120 && max(r, g, b) - min(r, g, b) < 25 ? 255 : 0
                    } else {
                        coverage = Int(footprints[offset + 3])
                    }
                    for channel in 0..<4 {
                        colors[offset + channel] = UInt8(Int(colors[offset + channel]) * coverage / 255)
                    }
                    continue
                }
                let inFurnitureArea = leftScene ? (90...815).contains(sourceX) && y >= 88
                                                : (1418...2098).contains(sourceX)
                guard inFurnitureArea else {
                    for channel in 0..<4 { colors[offset + channel] = 0 }
                    continue
                }
                // The blanket is close in hue to the old wall. Its interior stays opaque.
                if footprints[offset + 3] == 255 { continue }
                let difference = max(abs(Int(colors[offset]) - Int(wallColors[wallOffset])),
                                     abs(Int(colors[offset + 1]) - Int(wallColors[wallOffset + 1])),
                                     abs(Int(colors[offset + 2]) - Int(wallColors[wallOffset + 2])))
                guard difference < 31 else { continue }
                let coverage = max(0, difference - 10) * 255 / 21
                // Unmix the old wall color at the feathered edge before drawing over white.
                for channel in 0..<3 {
                    let matte = Int(wallColors[wallOffset + channel]) * (255 - coverage) / 255
                    colors[offset + channel] = UInt8(min(coverage, max(0, Int(colors[offset + channel]) - matte)))
                }
                colors[offset + 3] = UInt8(coverage)
            }
        }
        guard let result = art.makeImage() else { throw LoadingError.invalidImage("StudyRoom") }
        return NSImage(cgImage: result, size: rect.size)
    }

    // Source-image coordinates for the blanket and the pieces crossing the floor line.
    private static let furnitureOutlines: [[(CGFloat, CGFloat)]] = [
        [(234, 241), (240, 233), (248, 228), (261, 217), (273, 210), (490, 210),
         (491, 216), (500, 221), (512, 230), (519, 238), (519, 265), (491, 281), (234, 281)],
        [(92, 283), (522, 283), (522, 300), (513, 314), (507, 314), (501, 326), (494, 333),
         (456, 333), (456, 319), (158, 319), (143, 333), (92, 333)],
        [(562, 284), (591, 284), (591, 320), (588, 326), (562, 326)],
        [(773, 284), (809, 284), (807, 323), (778, 323)],
        [(1422, 283), (1544, 283), (1544, 316), (1540, 321), (1427, 321)],
        [(1857, 281), (1880, 281), (1880, 331), (1857, 331)],
        [(2058, 281), (2084, 281), (2084, 331), (2058, 331)]
    ]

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

    private static func buildEmptyDumbbellRack(in room: CGImage) throws -> CGImage {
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
        return patch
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
        case .water: tr("喝过水了嘛", "Had some water?")
        case .exercise: tr("运动好了嘛", "Done exercising?")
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
    private var milano: MilanoRoom?
    var theme: AppTheme = .cozyRoom {
        didSet {
            guard theme != oldValue else { return }
            milano = theme == .darkNotch ? MilanoRoom() : nil
            frog.darkHardware = milano != nil
            weatherCallout.theme = theme
            needsLayout = true
            needsDisplay = true
        }
    }

    /// `nil` = music stopped (no headphones), `false` = paused (headphones without bob/notes), `true` = playing (headphones + bob + notes).
    var musicState: Bool? = nil {
        didSet {
            guard musicState != oldValue else { return }
            frog.wearingHeadphones = (musicState != nil)
            if musicState == true && oldValue != true {
                musicStartTime = ProcessInfo.processInfo.systemUptime
            }
            refreshMusicMotion()
            needsDisplay = true
        }
    }
    var isMusicPlaying: Bool { musicState == true }
    private var musicTimer: Timer?
    private var musicStartTime: TimeInterval = 0
    private var musicClock: Double = 0
    private var musicSuspended = false

    func refreshMusicMotion(suspended: Bool? = nil) {
        if let suspended { musicSuspended = suspended }
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let shouldTick = isInteractive && !musicSuspended && musicState == true && !reduced && bedtimeSleep == nil && !onStage
        if shouldTick {
            guard musicTimer == nil else { return }
            if musicStartTime == 0 { musicStartTime = ProcessInfo.processInfo.systemUptime }
            let timer = Timer(timeInterval: 1.0 / 24, repeats: true) { [weak self] timer in
                MainActor.assumeIsolated {
                    guard let self else { timer.invalidate(); return }
                    self.musicClock = ProcessInfo.processInfo.systemUptime - self.musicStartTime
                    self.needsDisplay = true
                }
            }
            musicTimer = timer
            RunLoop.main.add(timer, forMode: .common)
        } else {
            musicTimer?.invalidate()
            musicTimer = nil
        }
    }
    var onWeatherSettings: (() -> Void)?
    var onDismissWeatherHint: (() -> Void)?
    var onWeatherVisibility: ((Bool) -> Void)?
    private let windowButton = ClearActionButton()
    private let weatherCallout = WeatherCallout(frame: .zero)
    private var forecastOpen = false
    let windowPainter = WindowPainter()
    var onDesk: (() -> Void)?
    private let deskButton = ClearActionButton()
    private let celebrationButton = ClearActionButton()
    var onDrink: (() -> Void)?
    var onExercise: (() -> Void)?
    var onBedClick: (() -> Void)?
    var onConfirmReminder: (() -> Void)?
    var metrics: NotchMetrics { didSet { needsLayout = true; needsDisplay = true } }
    var isInteractive: Bool = false {
        didSet {
            if oldValue != isInteractive {
                if !isInteractive { forecastOpen = false }
                refreshWindowAnimation()
                refreshMusicMotion()
                onWeatherVisibility?(isInteractive)
                updateWeatherVisibility()
            }
            coolerButton.isHidden = !isInteractive
            dumbbellRackButton.isHidden = !isInteractive
            bedButton.isHidden = !isInteractive
            deskButton.isHidden = !isInteractive
            celebrationButton.isHidden = !isInteractive || focusCelebration == nil
            syncInteractionButtons()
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
            refreshMusicMotion()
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
        didSet {
            if (oldValue == nil) != (focusCelebration == nil) {
                celebrationButton.isHidden = !isInteractive || focusCelebration == nil
                syncInteractionButtons()
                needsLayout = true
            }
            needsDisplay = true
        }
    }

    var currentGapUnits: CGFloat { roomLayout.gapUnits }

    private let artwork: RoomArtwork
    private let frog: FrogPainter
    private let coolerButton = ClearActionButton()
    private let dumbbellRackButton = ClearActionButton()
    private let bedButton = ClearActionButton()
    let agendaBubble = AgendaBubble(frame: .zero)
    var agendaGlance: CGFloat = 0 {
        didSet { needsDisplay = true }
    }

    func showAgenda(_ alert: AgendaAlert, position: String) {
        agendaBubble.present(alert, position: position)
        agendaBubble.isHidden = false
        syncInteractionButtons()
        needsLayout = true
    }

    func hideAgenda() {
        agendaGlance = 0
        agendaBubble.clear()
        syncInteractionButtons()
    }

    var onFrog: (() -> Void)?
    var onSeat: (() -> Void)?
    var onCancelSeatQuestion: (() -> Void)?
    private let frogButton = ClearActionButton()
    private let chairButton = ClearActionButton()
    private let seatButton = ClearActionButton()
    private var seatHovered = false { didSet { needsDisplay = true } }
    private var roam: RoamFrame?
    private var canChooseSeat = true
    private var questionAge: Double?
    private var seatTitle: String { roam == nil ? tr("离开座位", "Leave seat") : tr("回到座位", "Back to seat") }

    func displayRoam(_ frame: RoamFrame?, interactive: Bool, question: Double?) {
        let changed = canChooseSeat != interactive || (roam == nil) != (frame == nil) || (questionAge == nil) != (question == nil)
        roam = frame
        canChooseSeat = interactive
        questionAge = question
        if changed { syncInteractionButtons() }
        else if interactive { placeSeatControls(deskButton.isEnabled) }
        needsDisplay = true
    }

    private func placeSeatControls(_ available: Bool) {
        let layout = roomLayout
        let show = available && isInteractive && canChooseSeat
        frogButton.isHidden = !show
        chairButton.isHidden = !show || roam == nil
        seatButton.isHidden = !show || (questionAge ?? 0) < 0.22
        if seatButton.isHidden && seatHovered { seatHovered = false }
        chairButton.frame = layout.roomRect(CGRect(x:224,y:14,width:222,height:248))
        if case let .standing(p) = roam {
            frogButton.frame = layout.fullRoomRect(CGRect(x:p.x-76,y:63,width:152,height:225))
        } else {
            frogButton.frame = layout.roomRect(WaterBreak.sprite)
        }
        guard !seatButton.isHidden else { return }
        let r = frogButton.frame
        let w = AppLanguage.current == .english ? 96.0 : 70.0
        let left = r.midX > bounds.midX
        let x = left ? r.minX-w-4 : r.maxX+4
        seatButton.frame = CGRect(x:max(10,min(bounds.width-w-10,x)),y:max(metrics.camera.height+4,r.minY-34),width:w,height:28)
        seatButton.setAccessibilityLabel(seatTitle)
    }

    @objc private func askSeat() { onFrog?() }
    @objc private func chooseSeat() { onSeat?() }

    private func drawSeatQuestion() {
        guard !seatButton.isHidden, let age = questionAge,
              let c = NSGraphicsContext.current?.cgContext else { return }
        c.saveGState()
        defer { c.restoreGState() }
        c.setAlpha(min(1, (age-0.22)/0.16, max(0,(3.18-age)/0.22)))
        let r = seatButton.frame.insetBy(dx:1,dy:1)
        let shape = NSBezierPath(roundedRect:r,xRadius:8,yRadius:8)
        let s: CGFloat = r.midX < frogButton.frame.midX ? 1 : -1
        let x = r.midX+s*(r.width/2-10)
        let tail = NSBezierPath()
        tail.move(to:CGPoint(x:x-6*s,y:r.maxY-1))
        tail.line(to:CGPoint(x:x+8*s,y:r.maxY+7))
        tail.line(to:CGPoint(x:x+5*s,y:r.maxY-5))
        shape.lineWidth = 1.8
        tail.lineWidth = 1.8
        tail.lineJoinStyle = .round
        c.saveGState()
        c.translateBy(x:1.5,y:2)
        PaperAppearance.ink.setFill()
        shape.fill()
        tail.fill()
        c.restoreGState()
        (seatHovered ? NSColor.hex(0xffda62) : NSColor.hex(0xfffcf0)).setFill()
        PaperAppearance.ink.setStroke()
        shape.fill()
        shape.stroke()
        tail.fill()
        tail.stroke()
        let attrs:[NSAttributedString.Key:Any] = [.font:NSFont.boldSystemFont(ofSize:12),.foregroundColor:PaperAppearance.ink]
        let size = (seatTitle as NSString).size(withAttributes:attrs)
        (seatTitle as NSString).draw(at:CGPoint(x:r.midX-size.width/2,y:r.midY-size.height/2),withAttributes:attrs)
    }

    private func drawRoam(_ frame: RoamFrame, in layout: StudyRoomLayout) {
        switch frame {
        case .chair(let pose), .water(let pose):
            frog.draw(pose,in:layout)
        case .exercise(let fly):
            frog.draw(WaterBreak(at:0),in:layout)
            frog.draw(fly,in:layout,bounds:bounds,cameraHeight:metrics.camera.height)
        case .standing(let p):
            frog.draw(WaterBreak(at:0),in:layout)
            let rect = layout.fullRoomRect(CGRect(x:p.x-130,y:-8,width:260,height:312))
            let image = NSImage(cgImage:frog.roamingSprite(p),size:rect.size)
            guard let c = NSGraphicsContext.current?.cgContext else { return }
            c.saveGState()
            if p.mirrored {
                c.translateBy(x:rect.midX*2,y:0)
                c.scaleBy(x:-1,y:1)
            }
            image.draw(in:rect,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,
                       hints:[.interpolation:NSImageInterpolation.none])
            c.restoreGState()
        }
    }

    private let reminderBubbleButton = ClearActionButton()
    private var reminderBubbleHovered = false { didSet { needsDisplay = true } }

    init(metrics: NotchMetrics, artwork: RoomArtwork) {
        self.metrics = metrics
        self.artwork = artwork
        self.frog = FrogPainter(sprite: artwork.seatedFrog, dumbbell: artwork.dumbbell)
        super.init(frame: CGRect(origin: .zero, size: metrics.openSize))
        autoresizingMask = [.width, .height]
        for button in [deskButton, celebrationButton] {
            button.toolTip = tr("打开专注时长", "Open Focus Timer")
            button.setAccessibilityLabel(tr("打开专注时长", "Open Focus Timer"))
            button.target = self
            button.action = #selector(deskTapped)
            button.isHidden = true
            addSubview(button)
        }
        coolerButton.setAccessibilityLabel(tr("饮水机，喝水", "Water cooler · Take a sip"))
        coolerButton.action = #selector(drink)
        coolerButton.target = self
        coolerButton.isHidden = true
        addSubview(coolerButton)

        dumbbellRackButton.setAccessibilityLabel(tr("哑铃架，举哑铃做飞鸟", "Dumbbells · Do lateral raises"))
        dumbbellRackButton.action = #selector(exercise)
        dumbbellRackButton.target = self
        dumbbellRackButton.isHidden = true
        addSubview(dumbbellRackButton)

        bedButton.setAccessibilityLabel(tr("小床，上床睡觉或唤醒奶蛙", "Bed · Put Naifrog to sleep or wake it up"))
        bedButton.action = #selector(bedTapped)
        bedButton.target = self
        bedButton.isHidden = true
        addSubview(bedButton)

        frogButton.target = self
        frogButton.action = #selector(askSeat)
        frogButton.setAccessibilityLabel(tr("奶蛙", "Naifrog"))
        chairButton.setAccessibilityLabel(tr("回到座位", "Back to seat"))
        for button in [chairButton, seatButton] {
            button.target = self
            button.action = #selector(chooseSeat)
        }
        for button in [chairButton, frogButton, seatButton] {
            button.isHidden = true
            addSubview(button)
        }
        seatButton.addTrackingArea(NSTrackingArea(rect:.zero, options:[.mouseEnteredAndExited,.activeAlways,.inVisibleRect],owner:self,userInfo:nil))

        reminderBubbleButton.setAccessibilityLabel(tr("确认已完成提醒", "Confirm reminder"))
        reminderBubbleButton.action = #selector(confirmReminder)
        reminderBubbleButton.target = self
        reminderBubbleButton.isHidden = true
        addSubview(reminderBubbleButton)
        agendaBubble.isHidden = true
        agendaBubble.wantsLayer = true
        addSubview(agendaBubble)
        windowButton.setAccessibilityLabel(tr("窗外天气", "Weather"))
        windowButton.target = self
        windowButton.action = #selector(windowTapped)
        windowButton.isHidden = true
        addSubview(windowButton)
        weatherCallout.isHidden = true
        weatherCallout.onOpen = { [weak self] in self?.onWeatherSettings?() }
        weatherCallout.onClose = { [weak self] in
            guard let self else { return }
            self.forecastOpen = false
            if self.weatherCallout.display?.showHint == true { self.onDismissWeatherHint?() }
            self.updateWeatherVisibility()
        }
        addSubview(weatherCallout)
        windowPainter.onFrame = { [weak self] whole in
            guard let self, self.isInteractive else { return }
            if whole { self.needsDisplay = true }
            else { self.setNeedsDisplay(self.windowButton.frame.insetBy(dx: -2, dy: -2)) }
        }
        // Track the bobbing button itself. An inVisibleRect area on the canvas covers the entire room.
        reminderBubbleButton.addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self, userInfo: nil
        ))
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func updateWeather(_ display: WeatherDisplay) {
        weatherCallout.display = display
        windowPainter.setScene(display.scene)
        updateWeatherVisibility()
        needsLayout = true
    }

    func refreshWindowAnimation(suspended: Bool = false) {
        windowPainter.setVisible(isInteractive && !suspended,
                                 reduced: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        refreshMusicMotion(suspended: suspended)
    }

    @objc private func windowTapped() {
        if questionAge != nil { onCancelSeatQuestion?() }
        guard let display = weatherCallout.display else { return }
        if display.needsCity { onWeatherSettings?(); return }
        forecastOpen.toggle()
        updateWeatherVisibility()
    }

    private func updateWeatherVisibility() {
        let sleepIdle = bedtimeSleep == nil || bedtimeSleep?.stage == .sleepLoop
        let available = isInteractive && !onStage && agendaBubble.isHidden && reminderConfirmation == nil &&
            focusCelebration == nil && waterBreak == nil && dumbbellFly == nil && sleepIdle
        windowButton.isHidden = !available
        if !available { forecastOpen = false }
        weatherCallout.isHidden = !available || questionAge != nil || (!forecastOpen && weatherCallout.display?.showHint != true)
    }

    private func syncInteractionButtons() {
        updateWeatherVisibility()
        let idle = focusCelebration == nil && !onStage && agendaBubble.isHidden && waterBreak == nil && dumbbellFly == nil && bedtimeSleep == nil && reminderConfirmation == nil
        placeSeatControls(idle)
        deskButton.isEnabled = idle
        coolerButton.isEnabled = idle && canChooseSeat
        dumbbellRackButton.isEnabled = idle && canChooseSeat
        let sleeping = bedtimeSleep?.stage == .sleepLoop
        bedButton.isEnabled = (idle && canChooseSeat) || (sleeping && agendaBubble.isHidden)
        bedButton.toolTip = sleeping ? tr("点击叫醒奶蛙", "Wake Naifrog") : tr("点击让奶蛙去睡觉", "Put Naifrog to bed")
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
        reminderBubbleButton.setAccessibilityLabel(tr("\(confirm.text)，点击确认完成", "\(confirm.text) Click to confirm."))
        reminderBubbleButton.isHidden = false
        reminderBubbleButton.isEnabled = true
    }

    override func mouseEntered(with event: NSEvent) {
        if !seatButton.isHidden { seatHovered = true }
        if reminderConfirmation != nil && !(reminderConfirmation?.isDismissing ?? true) {
            reminderBubbleHovered = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        if seatHovered { seatHovered = false }
        if reminderBubbleHovered { reminderBubbleHovered = false }
    }

    private var breakoutWalk: BreakoutDrawing?
    private var screenOffset: CGFloat { metrics.panelFrame.minX - metrics.screenFrame.minX }

    func updateBreakout(_ frame: BreakoutFrame?) {
        if let frame, frame.hopTime == nil, !frame.usesOverlay {
            breakoutWalk = BreakoutDrawing(frame)
            needsDisplay = true
        } else if breakoutWalk != nil {
            breakoutWalk = nil
            needsDisplay = true
        }
        breakoutHop = frame?.hopTime.map { WaterBreak(at: $0) }
    }

    func hitsBreakout(at point: CGPoint) -> Bool {
        let local = CGPoint(x:point.x-metrics.screenFrame.minX, y:metrics.screenFrame.maxY-point.y)
        return breakoutWalk?.hits(local) == true
    }

    private(set) var breakoutHop: WaterBreak? {
        didSet { if oldValue != nil || breakoutHop != nil { needsDisplay = true } }
    }

    var onStage = false {
        didSet { refreshMusicMotion(); syncInteractionButtons(); needsDisplay = true }
    }

    var roomLayout: StudyRoomLayout {
        let inset = metrics.look(for: .open).topRadius
        let body = CGRect(x: inset, y: metrics.camera.height, width: max(0, bounds.width - 2 * inset),
                          height: max(0, bounds.height - metrics.camera.height))
        return StudyRoomLayout(in: body)
    }

    override func layout() {
        super.layout()
        let geometry = WindowGeometry(layout: roomLayout, cameraHeight: metrics.camera.height)
        windowButton.frame = milano == nil ? geometry.frame : MilanoRoom.window(roomLayout, metrics.camera.height)
        let available = max(145, roomLayout.right.midX - windowButton.frame.maxX - 24)
        let width = weatherCallout.display?.needsCity == true ? 148 : min(209, available)
        weatherCallout.frame = CGRect(x: windowButton.frame.maxX + 8, y: floor(windowButton.frame.midY - 22), width: width, height: 44)
        coolerButton.frame = roomLayout.cooler
        dumbbellRackButton.frame = roomLayout.dumbbellRack
        bedButton.frame = roomLayout.bed
        deskButton.frame = roomLayout.roomRect(CGRect(x: 230, y: 20, width: 475, height: 245))
        if let celebration = focusCelebration {
            let w = ceil((celebration.label as NSString).size(withAttributes: [.font:NSFont.boldSystemFont(ofSize:10.5)]).width) + 20
            celebrationButton.frame = CGRect(x:roomLayout.walkway.midX-w/2, y:metrics.camera.height+9, width:w, height:30)
        }
        syncInteractionButtons()
        var eye = roomLayout.roomRect(CGRect(x: 316, y: 34, width: 1, height: 1)).origin
        if case let .standing(p) = roam {
            eye = roomLayout.fullRoomPoint(CGPoint(x:p.x,y:70))
        }
        let size = AgendaBubble.size
        agendaBubble.frame = CGRect(x: roam == nil ? max(14, floor(eye.x-size.width-7)) : min(bounds.width-size.width-14,max(14,eye.x-size.width/2)),
                                    y: max(metrics.camera.height + 4, floor(eye.y - size.height - 4)),
                                    width: size.width, height: size.height)
        updateReminderBubbleButton()
    }

    @objc private func deskTapped() { onDesk?() }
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

        let actionFade = focusCelebration?.transition.active ?? waterBreak?.active ?? 0
        let seatedWithMusic = roam == nil && musicState != nil && bedtimeSleep == nil && dumbbellFly == nil
            && waterBreak == nil && focusCelebration == nil && !onStage
        var chairFade: CGFloat = onStage ? (breakoutHop?.active ?? 1) : bedtimeSleep?.active ?? dumbbellFly?.active ?? (seatedWithMusic ? 1 : actionFade)
        let geometry = WindowGeometry(layout: layout, cameraHeight: cameraHeight)
        var empty = dumbbellFly?.rackEmpty == true
        if let roam {
            if case let .chair(pose) = roam { chairFade = pose.active } else { chairFade = 1 }
            if case let .exercise(pose) = roam { empty = pose.rackEmpty }
        }
        if let milano {
            milano.draw(in: context.cgContext, bounds: bounds, room: layout, camera: cameraHeight,
                        weather: windowPainter, emptyRack: empty, frog: artwork.seatedFrog, seated: 1 - chairFade)
        } else {
            drawBackdrop(floorY: layout.scene.minY + RoomArtwork.floorInset * layout.scale)
            draw(empty ? artwork.bedAndEmptyRack : artwork.bedAndRack, in: layout.left)
            drawDesk(in: layout.right, emptyChairFraction: chairFade, context: context.cgContext)
            if geometry.unit >= 1 {
                windowPainter.drawWindow(geometry, in: context.cgContext)
                RoomDecor.shelf.draw(at: CGPoint(x: layout.right.midX + layout.right.width * 0.14, y: geometry.center.y),
                                     unit: geometry.unit)
            }
        }
        windowPainter.drawDeskLamp(in: context.cgContext, layout: layout, dark: milano != nil)

        if (onStage && breakoutHop == nil) || (milano != nil && (bedtimeSleep != nil || dumbbellFly != nil || focusCelebration?.reduced == false)) {
            frog.draw(WaterBreak(at: 0), in: layout)
        }
        if let roam {
            drawRoam(roam, in: layout)
            if musicState == true && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
               case let .standing(p) = roam {
                let noteAnchor = CGPoint(x: p.x - (layout.right.minX - layout.left.minX) / max(0.001, layout.scale), y: 20)
                drawPixelMusicNotes(in: context.cgContext, layout: layout, origin: noteAnchor, dark: milano != nil)
            }
        } else if let sleep = bedtimeSleep {
            frog.draw(sleep, in: layout)
        } else if let fly = dumbbellFly {
            frog.draw(fly, in: layout, bounds: bounds, cameraHeight: cameraHeight)
        } else if let celebration = focusCelebration, !celebration.reduced {
            frog.drawCelebration(celebration, in: layout)
        } else if let hop = breakoutHop {
            frog.draw(hop, in: layout)
        } else if seatedWithMusic {
            let glanceActive = reminderConfirmation != nil || questionAge != nil || agendaGlance > 0.01
            drawSeatedMusicFrog(in: context.cgContext, layout: layout,
                                playing: musicState == true && !glanceActive && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
                                dark: milano != nil)
        } else if !onStage {
            frog.draw(waterBreak ?? WaterBreak(at: 0), in: layout)
        }

        if roam == nil {
            let glance = questionAge.map { min(1, $0/0.18, max(0,(3.18-$0)/0.22)) }
            drawSeatedSideGlance(glance: reminderConfirmation?.glance ?? glance ?? agendaGlance, in: layout)
        }
        let pane = milano == nil ? geometry.frame : MilanoRoom.window(layout, cameraHeight)
        windowPainter.drawLight(in: bounds, layout: layout, pane: pane, context: context.cgContext, dark: milano != nil)
        windowPainter.drawDeskLampGlow(in: context.cgContext, layout: layout, dark: milano != nil)

        if let walk = breakoutWalk {
            context.saveGraphicsState()
            context.cgContext.translateBy(x:-screenOffset, y:0)
            walk.draw(in:context.cgContext, bounds:bounds)
            context.restoreGraphicsState()
        }
        if let celebration = focusCelebration {
            drawCelebrationBadge(celebration, in: layout)
        }

        drawSeatQuestion()
        if let confirm = reminderConfirmation {
            drawReminderConfirmationBubble(confirm, in: layout)
        }

        context.restoreGraphicsState()
    }

    private func drawBackdrop(floorY: CGFloat) {
        PaperAppearance.draw(in: CGRect(x: 0, y: 0, width: bounds.width, height: floorY - 7))
        PaperAppearance.ink.setFill()
        CGRect(x: 0, y: floorY - 7, width: bounds.width, height: 7).fill()
        NSColor.hex(0xECE8DF).setFill()
        CGRect(x: 0, y: floorY - 5.6, width: bounds.width, height: 4).fill()

        let floorDepth = bounds.maxY - floorY
        let marks: [CGFloat] = [0, 0.18, 0.38, 0.66, 1]
        let seam = NSColor.hex(0x6F675B, alpha: 0.3)
        for row in 0..<(marks.count - 1) {
            let y = floorY + marks[row] * floorDepth
            let height = (marks[row + 1] - marks[row]) * floorDepth
            (row.isMultiple(of: 2) ? PaperAppearance.floor : PaperAppearance.alternateFloor).setFill()
            CGRect(x: 0, y: y, width: bounds.width, height: height).fill()
            seam.setFill()
            if row > 0 { CGRect(x: 0, y: y, width: bounds.width, height: 0.7).fill() }
            for x in stride(from: CGFloat(18 + row * 73 % 95), to: bounds.width, by: 108) {
                CGRect(x: x, y: y + 0.7, width: 0.75, height: max(0, height - 0.7)).fill()
            }
        }
    }

    private func drawDesk(in rect: CGRect, emptyChairFraction fraction: CGFloat, context: CGContext) {
        if fraction <= 0 {
            draw(artwork.deskAndCooler, in: rect)
        } else if fraction >= 1 {
            draw(artwork.deskAndEmptyChair, in: rect)
        } else {
            // Blend the two transparent states together before compositing over the wallpaper.
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            artwork.deskAndCooler.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1 - fraction,
                                      respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
            artwork.deskAndEmptyChair.draw(in: rect, from: .zero, operation: .plusLighter, fraction: fraction,
                                          respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
            context.endTransparencyLayer()
        }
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
            .foregroundColor: PaperAppearance.ink.withAlphaComponent(confirm.alpha)
        ]
        let textSize = (confirm.text as NSString).size(withAttributes: attrs)
        let padLeft: CGFloat = 10
        let padRight: CGFloat = 24 // space for subtle confirmation check circle
        let padY: CGFloat = 5.5
        let bw = ceil(textSize.width + padLeft + padRight)
        let bh = ceil(textSize.height + padY * 2)

        // Keep the bubble on the wall to the left of the shelf.
        let anchor = CGPoint(x: frogTopLeft.x - 2, y: frogTopLeft.y - 2)
        let bx = max(14, min(bounds.width - bw - 14, anchor.x - bw - 7))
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

        let fillColor = (hovered ? PaperAppearance.yellow : PaperAppearance.surface).withAlphaComponent(alpha)
        let strokeColor = PaperAppearance.ink.withAlphaComponent(alpha)

        cg.saveGState()
        cg.setShouldAntialias(true)
        cg.translateBy(x: geom.anchor.x, y: geom.anchor.y)
        cg.scaleBy(x: confirm.scale, y: confirm.scale)
        cg.translateBy(x: -geom.anchor.x, y: -geom.anchor.y)

        let rect = geom.rect
        let pill = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
        strokeColor.setFill()
        NSBezierPath(roundedRect: rect.offsetBy(dx: 1.5, dy: 1.5), xRadius: 6, yRadius: 6).fill()
        fillColor.setFill()
        pill.fill()

        // Cute pointer tail aiming down-right at the seated frog's head
        let tail = NSBezierPath()
        tail.move(to: CGPoint(x: geom.tailBaseX - 4.4, y: rect.maxY - 1.2))
        tail.line(to: geom.anchor)
        tail.line(to: CGPoint(x: geom.tailBaseX + 4.4, y: rect.maxY - 1.2))
        tail.close()
        fillColor.setFill()
        tail.fill()

        strokeColor.setStroke()
        pill.lineWidth = 1.6
        pill.stroke()

        let tailEdge = NSBezierPath()
        tailEdge.move(to: CGPoint(x: geom.tailBaseX - 4.4, y: rect.maxY - 0.3))
        tailEdge.line(to: geom.anchor)
        tailEdge.line(to: CGPoint(x: geom.tailBaseX + 4.4, y: rect.maxY - 0.3))
        tailEdge.lineWidth = pill.lineWidth
        tailEdge.lineJoinStyle = .round
        tailEdge.stroke()

        // Seamless join at tail base
        fillColor.setFill()
        CGRect(x: geom.tailBaseX - 3.8, y: rect.maxY - 2.3, width: 7.6, height: 3.0).fill()

        // Bubble prompt text ("喝过水了嘛" / "运动好了嘛")
        (confirm.text as NSString).draw(at: geom.textOrigin, withAttributes: geom.textAttrs)

        // Subtle clickable confirmation checkmark badge on the right side of the bubble
        let badgeRadius: CGFloat = 6.2
        let badgeRect = CGRect(x: geom.checkCenter.x - badgeRadius, y: geom.checkCenter.y - badgeRadius,
                               width: badgeRadius * 2, height: badgeRadius * 2)
        (hovered ? PaperAppearance.ink : PaperAppearance.yellow).withAlphaComponent(alpha).setFill()
        NSBezierPath(ovalIn: badgeRect).fill()

        let check = NSBezierPath()
        check.move(to: CGPoint(x: geom.checkCenter.x - 3.0, y: geom.checkCenter.y + 0.2))
        check.line(to: CGPoint(x: geom.checkCenter.x - 0.7, y: geom.checkCenter.y + 2.4))
        check.line(to: CGPoint(x: geom.checkCenter.x + 3.1, y: geom.checkCenter.y - 2.2))
        (hovered ? PaperAppearance.surface : PaperAppearance.ink).withAlphaComponent(alpha).setStroke()
        check.lineWidth = 1.45
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        check.stroke()

        cg.restoreGState()
    }

    private func drawCelebrationBadge(_ celebration: FocusCelebrationState, in layout: StudyRoomLayout) {
        let frogTop = CGPoint(x: layout.walkway.midX, y: metrics.camera.height + 39)
        let bob = celebration.reduced ? 0 : sin(celebration.time * 4.2) * 2
        let alpha = celebration.alpha
        if celebration.dancing {
            for side: CGFloat in [-1, 1] {
                for i in 0..<3 {
                    let t = (celebration.time * 1.5 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                    let x = layout.walkway.midX + side * (38 + 36 * t)
                    let y = layout.scene.midY - 4 - 53 * t + CGFloat(i % 2) * 14
                    let radius = 4 * sin(.pi * t)
                    NSColor.hex(i == 1 ? 0xff9462 : 0xffd348).setFill()
                    CGRect(x: x - radius, y: y - 1, width: radius * 2, height: 2).fill()
                    CGRect(x: x - 1, y: y - radius, width: 2, height: radius * 2).fill()
                }
            }
        }

        guard !celebration.label.isEmpty else { return }
        // Cozy pill badge floating near the frog
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10.5, weight: .bold),
            .foregroundColor: NSColor.hex(0x36250B, alpha: alpha)
        ]
        let text = celebration.label as NSString
        let size = text.size(withAttributes: attrs)
        let pillW = size.width + 18
        let pillH: CGFloat = 22
        let pillRect = CGRect(x: min(bounds.width - pillW - 18, max(20, frogTop.x - pillW * 0.5)),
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

    private func drawSeatedMusicFrog(in ctx: CGContext, layout: StudyRoomLayout, playing: Bool, dark: Bool) {
        let beatPhase = musicClock * (104.0 / 60.0) * .pi * 2
        let bob = playing ? CGFloat(0.5 - 0.5 * cos(beatPhase)) : 0
        let sway = playing ? CGFloat(sin(beatPhase * 0.5)) : 0
        let pivot = layout.roomRect(CGRect(x: 342, y: 177, width: 1, height: 1)).origin
        let spriteRect = layout.roomRect(WaterBreak.sprite)
        let scale = layout.scale

        ctx.saveGState()
        ctx.translateBy(x: pivot.x, y: pivot.y + bob * 2.4 * scale)
        ctx.rotate(by: 0.022 * bob + 0.012 * sway)
        ctx.translateBy(x: -pivot.x, y: -pivot.y)

        ctx.saveGState()
        ctx.interpolationQuality = .none
        ctx.translateBy(x: spriteRect.minX, y: spriteRect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(artwork.seatedFrog, in: CGRect(origin: .zero, size: spriteRect.size))
        ctx.restoreGState()

        // Pixel-crisp coral-orange & cream headphones matching MusicHeadView
        ctx.saveGState()
        ctx.translateBy(x: layout.right.minX, y: layout.right.minY)
        ctx.scaleBy(x: scale, y: scale)
        ctx.setShouldAntialias(false)
        func fill(_ hex: Int, alpha: CGFloat = 1) { ctx.setFillColor(NSColor.hex(hex, alpha: alpha).cgColor) }
        func stroke(_ hex: Int, width: CGFloat, alpha: CGFloat = 1) {
            ctx.setStrokeColor(NSColor.hex(hex, alpha: alpha).cgColor)
            ctx.setLineWidth(width); ctx.setLineCap(.round); ctx.setLineJoin(.round)
        }
        let band = CGMutablePath()
        band.move(to: CGPoint(x: 310, y: 66))
        band.addCurve(to: CGPoint(x: 334, y: 31), control1: CGPoint(x: 300, y: 42), control2: CGPoint(x: 314, y: 27))
        band.addCurve(to: CGPoint(x: 344, y: 35), control1: CGPoint(x: 339, y: 31), control2: CGPoint(x: 342, y: 33))
        stroke(0x573529, width: 11.5); ctx.addPath(band); ctx.strokePath()
        stroke(0xFAE9CE, width: 6.5); ctx.addPath(band); ctx.strokePath()
        stroke(0xFFF6E8, width: 2.2, alpha: 0.75); ctx.addPath(band); ctx.strokePath()

        fill(0x573529); ctx.fill(CGRect(x: 305, y: 56, width: 10, height: 8))
        fill(0xE8D4B4); ctx.fill(CGRect(x: 307, y: 58, width: 6, height: 4))

        let cupRect = CGRect(x: 296, y: 59, width: 26, height: 34)
        fill(0x8A5218, alpha: 0.30); ctx.fillEllipse(in: cupRect.offsetBy(dx: 3, dy: 3))
        fill(0x573529)
        ctx.addPath(CGPath(roundedRect: cupRect.insetBy(dx: -3, dy: -3), cornerWidth: 12, cornerHeight: 12, transform: nil))
        ctx.fillPath()
        fill(0xFF9863)
        ctx.addPath(CGPath(roundedRect: cupRect, cornerWidth: 10, cornerHeight: 10, transform: nil))
        ctx.fillPath()
        fill(0xE07442)
        ctx.addPath(CGPath(roundedRect: CGRect(x: 314, y: 63, width: 6, height: 26), cornerWidth: 3, cornerHeight: 3, transform: nil))
        ctx.fillPath()
        fill(0xFFC6A0); ctx.fill(CGRect(x: 301, y: 65, width: 5, height: 14))
        fill(0xFFE6D1); ctx.fill(CGRect(x: 302, y: 66, width: 3, height: 6))
        ctx.restoreGState()
        ctx.restoreGState()

        if musicState == true && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            drawPixelMusicNotes(in: ctx, layout: layout, origin: CGPoint(x: 328, y: 18), dark: dark)
        }
    }

    private func drawPixelMusicNotes(in ctx: CGContext, layout: StudyRoomLayout, origin: CGPoint, dark: Bool) {
        let singleNote = ["...##.", "...###", "...#.#", "...#..", ".###..", "####..", ".##..."]
        let doubleNote = ["...######", "...#....#", "...######", "...#....#", ".###..###", "####.####", ".##...##."]
        let period = 2.6
        let notes: [(offset: Double, isDouble: Bool, dx: CGFloat, dy: CGFloat, lightHex: Int, darkHex: Int)] = [
            (0.0, false, 26, 0, 0xE59A2E, 0xF8D56B),
            (1.3, true, -26, -6, 0xE87A52, 0xFFA778)
        ]
        ctx.saveGState()
        ctx.translateBy(x: layout.right.minX, y: layout.right.minY)
        ctx.scaleBy(x: layout.scale, y: layout.scale)
        ctx.setShouldAntialias(false)
        for n in notes {
            let u = (musicClock + n.offset).truncatingRemainder(dividingBy: period) / period
            let enter = min(1, max(0, u / 0.18))
            let exit = 1 - min(1, max(0, (u - 0.68) / 0.32))
            let alpha = CGFloat(enter * enter * (3 - 2 * enter) * exit * exit * (3 - 2 * exit))
            guard alpha > 0.02 else { continue }
            let px = origin.x + n.dx + CGFloat(sin(u * .pi * 2.5)) * 8.5
            let py = origin.y + n.dy - CGFloat(u) * 44
            let grid = n.isDouble ? doubleNote : singleNote
            let cell: CGFloat = 3.2
            let fillHex = dark ? n.darkHex : n.lightHex
            let outlineHex = dark ? 0x2B1E13 : 0x52341C
            if dark {
                ctx.setFillColor(NSColor.hex(fillHex, alpha: alpha * 0.20).cgColor)
                ctx.fillEllipse(in: CGRect(x: px - 6, y: py - 6, width: CGFloat(grid[0].count) * cell + 12, height: CGFloat(grid.count) * cell + 12))
            }
            ctx.setFillColor(NSColor.hex(outlineHex, alpha: alpha * 0.85).cgColor)
            for (r, row) in grid.enumerated() {
                for (c, ch) in row.enumerated() where ch == "#" {
                    ctx.fill(CGRect(x: px + CGFloat(c) * cell - 1.2, y: py + CGFloat(r) * cell - 1.2, width: cell + 2.4, height: cell + 2.4))
                }
            }
            ctx.setFillColor(NSColor.hex(fillHex, alpha: alpha).cgColor)
            for (r, row) in grid.enumerated() {
                for (c, ch) in row.enumerated() where ch == "#" {
                    ctx.fill(CGRect(x: px + CGFloat(c) * cell, y: py + CGFloat(r) * cell, width: cell, height: cell))
                }
            }
        }
        ctx.restoreGState()
    }

    private func draw(_ image: NSImage, in rect: CGRect) {
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1,
                   respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
    }
}

#if WINDOWS_ART
extension RoomCanvas {
    func exportBeat(_ time: Double) { musicClock = time }
    var exportTargets: [String:NSView] {
        ["window":windowButton, "water":coolerButton, "move":dumbbellRackButton,
         "bed":bedButton, "desk":deskButton, "seat":chairButton, "frog":frogButton, "ok":reminderBubbleButton]
    }
}
#endif
