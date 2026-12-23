import AppKit

enum RoomSize: String, CaseIterable {
    case compact, regular, large

    var canvas: CGSize {
        switch self {
        case .compact: CGSize(width: 512, height: 224)
        case .regular: CGSize(width: 560, height: 236)
        case .large: CGSize(width: 640, height: 272)
        }
    }

    var title: String {
        switch self {
        case .compact: tr("紧凑", "Small")
        case .regular: tr("标准", "Medium")
        case .large: tr("宽敞", "Large")
        }
    }
}

enum NonNotchCollapsedStyle: String, CaseIterable {
    case hidden
    case floatingHead

    private static let styleKey = "nonNotchCollapsedStyle"
    private static let headFractionKey = "nonNotchHeadFraction"

    var title: String {
        switch self {
        case .hidden: tr("完全隐藏", "Hidden")
        case .floatingHead: tr("顶部露头", "Top Head")
        }
    }

    static func load(from defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: styleKey).flatMap(Self.init(rawValue:)) ?? .hidden
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.styleKey)
    }

    static func loadHeadFraction(from defaults: UserDefaults = .standard) -> CGFloat {
        guard defaults.object(forKey: headFractionKey) != nil else { return 0.5 }
        return min(1, max(0, CGFloat(defaults.double(forKey: headFractionKey))))
    }

    static func saveHeadFraction(_ value: CGFloat, to defaults: UserDefaults = .standard) {
        defaults.set(Double(min(1, max(0, value))), forKey: headFractionKey)
    }
}

enum NotchPhase {
    case closed, hovering, open
}

struct NotchMetrics {
    // Panel geometry follows Tabbi v1.0.6. See THIRD_PARTY_NOTICES.
    static let hoverDelay = 0.25
    static let edgeHoverDelay = 0.20
    static let closeDelay = 0.25
    static let wingWidth: CGFloat = 34
    static let motionDuration = 0.23
    static let fastCloseDuration = 0.10
    static let floatingHeadSize = CGSize(width: 28, height: 24)
    static let floatingHeadMargin: CGFloat = 6

    let screenFrame: CGRect
    let centerX: CGFloat
    let camera: CGSize
    let roomSize: RoomSize
    let hasPhysicalNotch: Bool
    let collapsedStyle: NonNotchCollapsedStyle
    let headFraction: CGFloat

    init(screen: NSScreen, roomSize: RoomSize,
         collapsedStyle: NonNotchCollapsedStyle = .hidden,
         headFraction: CGFloat = 0.5) {
        let frame = screen.frame
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            let width = frame.width - left.width - right.width
            if width > 0 {
                self.init(screenFrame: frame, centerX: frame.minX + left.width + width / 2,
                          camera: CGSize(width: width, height: screen.safeAreaInsets.top),
                          roomSize: roomSize, hasPhysicalNotch: true,
                          collapsedStyle: collapsedStyle, headFraction: headFraction)
                return
            }
        }
        let menuHeight = max(frame.maxY - screen.visibleFrame.maxY, 24)
        self.init(screenFrame: frame, centerX: frame.midX,
                  camera: CGSize(width: 190, height: menuHeight), roomSize: roomSize,
                  hasPhysicalNotch: false, collapsedStyle: collapsedStyle, headFraction: headFraction)
    }

    init(screenFrame: CGRect, centerX: CGFloat, camera: CGSize, roomSize: RoomSize,
         hasPhysicalNotch: Bool = true,
         collapsedStyle: NonNotchCollapsedStyle = .hidden,
         headFraction: CGFloat = 0.5) {
        self.screenFrame = screenFrame
        self.centerX = centerX
        self.camera = camera
        self.roomSize = roomSize
        self.hasPhysicalNotch = hasPhysicalNotch
        self.collapsedStyle = collapsedStyle
        self.headFraction = min(1, max(0, headFraction))
    }

    var hidesCollapsedBar: Bool { !hasPhysicalNotch }

    var topEdgeTriggerRect: CGRect {
        let width = min(180, max(120, openSize.width * 0.36))
        return CGRect(x: centerX - width / 2, y: screenFrame.maxY - 3, width: width, height: 4)
    }

    var floatingHeadFrame: CGRect {
        let size = Self.floatingHeadSize
        let minX = screenFrame.minX + Self.floatingHeadMargin
        let maxX = max(minX, screenFrame.maxX - Self.floatingHeadMargin - size.width)
        let x = (minX + (maxX - minX) * headFraction).rounded()
        return CGRect(x: x, y: screenFrame.maxY - size.height, width: size.width, height: size.height)
    }

    func headFraction(forOriginX originX: CGFloat) -> CGFloat {
        let minX = screenFrame.minX + Self.floatingHeadMargin
        let maxX = max(minX, screenFrame.maxX - Self.floatingHeadMargin - Self.floatingHeadSize.width)
        guard maxX > minX else { return 0.5 }
        return min(1, max(0, (originX - minX) / (maxX - minX)))
    }

    var openSize: CGSize {
        let centeredWidth = 2 * min(centerX - screenFrame.minX, screenFrame.maxX - centerX)
        return CGSize(width: min(roomSize.canvas.width, max(centeredWidth - 24, 1)),
                      height: min(roomSize.canvas.height, max(screenFrame.height - 48, 1)))
    }

    var panelFrame: CGRect { screenRect(for: .open) }

    func screenRect(for phase: NotchPhase) -> CGRect {
        if !hasPhysicalNotch && phase != .open {
            return collapsedStyle == .floatingHead ? floatingHeadFrame : topEdgeTriggerRect
        }
        let size = look(for: phase).size
        return CGRect(x: centerX - size.width / 2, y: screenFrame.maxY - size.height,
                      width: size.width, height: size.height)
    }

    func look(for phase: NotchPhase) -> NotchLook {
        let closedWidth = camera.width + 2 * Self.wingWidth + 12
        switch phase {
        case .closed:
            if !hasPhysicalNotch {
                return NotchLook(size: CGSize(width: min(closedWidth, openSize.width), height: 2),
                                 topRadius: 6, bottomRadius: 10, roomAlpha: 0)
            }
            return NotchLook(size: CGSize(width: min(closedWidth, openSize.width), height: camera.height),
                             topRadius: 6, bottomRadius: 10, roomAlpha: 0)
        case .hovering:
            if !hasPhysicalNotch {
                return NotchLook(size: CGSize(width: min(closedWidth, openSize.width), height: 2),
                                 topRadius: 6, bottomRadius: 10, roomAlpha: 0)
            }
            return NotchLook(size: CGSize(width: min(closedWidth + 16, openSize.width),
                                           height: camera.height + 4),
                             topRadius: 6, bottomRadius: 10, roomAlpha: 0)
        case .open:
            return NotchLook(size: openSize, topRadius: 12, bottomRadius: 26, roomAlpha: 1)
        }
    }
}

struct NotchLook {
    let size: CGSize
    let topRadius: CGFloat
    let bottomRadius: CGFloat
    let roomAlpha: CGFloat

    func toward(_ next: Self, fraction: CGFloat) -> Self {
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * fraction }
        return Self(size: CGSize(width: mix(size.width, next.size.width),
                                 height: mix(size.height, next.size.height)),
                    topRadius: mix(topRadius, next.topRadius),
                    bottomRadius: mix(bottomRadius, next.bottomRadius),
                    roomAlpha: mix(roomAlpha, next.roomAlpha))
    }
}

struct StudyRoomLayout {
    let scene: CGRect
    let left: CGRect
    let walkway: CGRect
    let right: CGRect

    var scale: CGFloat { right.height / 280 }
    var gapUnits: CGFloat { scale > 0 ? walkway.width / scale : 146 }

    func roomRect(_ source: CGRect) -> CGRect {
        let s = scale
        return CGRect(x: right.minX + source.minX * s, y: right.minY + source.minY * s,
                      width: source.width * s, height: source.height * s)
    }

    func fullRoomRect(_ source: CGRect) -> CGRect {
        let s = scale
        return CGRect(x: left.minX + source.minX * s, y: left.minY + source.minY * s,
                      width: source.width * s, height: source.height * s)
    }

    func fullRoomPoint(_ point: CGPoint) -> CGPoint {
        let s = scale
        return CGPoint(x: left.minX + point.x * s, y: left.minY + point.y * s)
    }

    var cooler: CGRect {
        roomRect(CGRect(x: 25, y: 18, width: 118, height: 238)).insetBy(dx: -3, dy: -2)
    }

    var dumbbellRack: CGRect {
        fullRoomRect(CGRect(x: 520, y: 122, width: 254, height: 146)).insetBy(dx: -3, dy: -2)
    }

    var bed: CGRect {
        fullRoomRect(CGRect(x: 45, y: 92, width: 440, height: 176)).insetBy(dx: -3, dy: -2)
    }

    // Two fixed-width furnishing blocks at a common scale. Only the blank strip reflows.
    init(in bounds: CGRect) {
        let leftUnits: CGFloat = 786
        let rightUnits: CGFloat = 730
        let idealWalkway: CGFloat = 146
        let maximumWalkway: CGFloat = 185
        let imageHeight: CGFloat = 280
        let scale = min(bounds.width / (leftUnits + rightUnits + idealWalkway),
                        bounds.height / imageHeight)
        let leftWidth = leftUnits * scale
        let rightWidth = rightUnits * scale
        let gapWidth = min(max(bounds.width - leftWidth - rightWidth, 0), maximumWalkway * scale)
        let height = imageHeight * scale
        let width = leftWidth + gapWidth + rightWidth
        let x = bounds.midX - width / 2
        // Leave more of the extra height for the wall than for the floor.
        let y = bounds.minY + ((bounds.height - height) * 0.72).rounded()
        scene = CGRect(x: x, y: y, width: width, height: height)
        left = CGRect(x: x, y: y, width: leftWidth, height: height)
        walkway = CGRect(x: left.maxX, y: y, width: gapWidth, height: height)
        right = CGRect(x: walkway.maxX, y: y, width: rightWidth, height: height)
    }
}
