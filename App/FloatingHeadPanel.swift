import AppKit

/// Ultra-compact top-edge draggable frog head panel for non-notched screens when
/// `NonNotchCollapsedStyle.floatingHead` is selected. Draws no black notch bar;
/// drags horizontally along the top edge and opens the room on click or hover.
@MainActor
final class FloatingHeadPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    var onClick: (() -> Void)?
    var onDragMoved: ((CGFloat) -> Void)?
    var onDragEnded: ((CGFloat) -> Void)?
    var onHoverChanged: ((Bool) -> Void)?

    private let headView: FloatingHeadContentView
    private var currentMetrics: NotchMetrics
    private(set) var isDragging = false

    init(metrics: NotchMetrics, headImage: NSImage) {
        self.currentMetrics = metrics
        self.headView = FloatingHeadContentView(headImage: headImage)
        super.init(contentRect: metrics.floatingHeadFrame,
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        animationBehavior = .none
        isReleasedWhenClosed = false
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        acceptsMouseMovedEvents = true
        contentView = headView

        headView.onClick = { [weak self] in self?.onClick?() }
        headView.onHoverChanged = { [weak self] inside in self?.onHoverChanged?(inside) }
        headView.onDragDelta = { [weak self] dx, finished in
            self?.handleDrag(deltaX: dx, finished: finished)
        }
    }

    func update(metrics: NotchMetrics, visible: Bool) {
        currentMetrics = metrics
        let target = metrics.floatingHeadFrame
        if frame != target {
            setFrame(target, display: true)
        }
        headView.musicHead.collapsed = visible
        if visible {
            if !isVisible { orderFrontRegardless() }
        } else if isVisible {
            orderOut(nil)
        }
    }

    func setMusicState(_ playing: Bool?) {
        headView.musicHead.setState(playing)
        headView.needsDisplay = true
    }

    func refreshMusicMotion() {
        headView.musicHead.refreshMotion()
    }

    func setFrogAway(_ away: Bool) {
        headView.frogAway = away
    }

    private func handleDrag(deltaX: CGFloat, finished: Bool) {
        let minX = currentMetrics.screenFrame.minX + NotchMetrics.floatingHeadMargin
        let maxX = max(minX, currentMetrics.screenFrame.maxX - NotchMetrics.floatingHeadMargin - frame.width)
        let clampedX = min(maxX, max(minX, (frame.origin.x + deltaX).rounded()))
        let newOrigin = CGPoint(x: clampedX, y: currentMetrics.screenFrame.maxY - frame.height)
        setFrameOrigin(newOrigin)
        let fraction = currentMetrics.headFraction(forOriginX: clampedX)
        isDragging = !finished
        if finished {
            onDragEnded?(fraction)
        } else {
            onDragMoved?(fraction)
        }
    }
}

private final class FloatingHeadContentView: FlippedView {
    var onClick: (() -> Void)?
    var onHoverChanged: ((Bool) -> Void)?
    var onDragDelta: ((CGFloat, Bool) -> Void)?

    let musicHead: MusicHeadView
    private let headImage: NSImage
    var frogAway = false {
        didSet {
            musicHead.alphaValue = frogAway ? 0.55 : 1
            needsDisplay = true
        }
    }

    private var hovered = false { didSet { needsDisplay = true } }
    private var tracking: NSTrackingArea?
    private var dragStartScreenX: CGFloat = 0
    private var lastScreenX: CGFloat = 0
    private var movedBeyondThreshold = false

    init(headImage: NSImage) {
        self.headImage = headImage
        self.musicHead = MusicHeadView(head: headImage)
        super.init(frame: CGRect(origin: .zero, size: NotchMetrics.floatingHeadSize))
        wantsLayer = true
        toolTip = tr("点击展开奶蛙，按住可左右拖动位置", "Click to open Naifrog · Drag to move along top edge")
        setAccessibilityLabel(tr("奶蛙顶部小头像", "Naifrog top frog head"))
        addSubview(musicHead)
    }

    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard tracking == nil else { return }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func layout() {
        super.layout()
        let side = min(bounds.width, bounds.height)
        musicHead.frame = CGRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2,
                                 width: side, height: side)
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        onHoverChanged?(true)
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        onHoverChanged?(false)
    }

    override func mouseDown(with event: NSEvent) {
        let sx = NSEvent.mouseLocation.x
        dragStartScreenX = sx
        lastScreenX = sx
        movedBeyondThreshold = false
    }

    override func mouseDragged(with event: NSEvent) {
        let sx = NSEvent.mouseLocation.x
        if !movedBeyondThreshold && abs(sx - dragStartScreenX) >= 4 {
            movedBeyondThreshold = true
        }
        guard movedBeyondThreshold else { return }
        let delta = sx - lastScreenX
        lastScreenX = sx
        if delta != 0 {
            onDragDelta?(delta, false)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if movedBeyondThreshold {
            let sx = NSEvent.mouseLocation.x
            onDragDelta?(sx - lastScreenX, true)
            movedBeyondThreshold = false
        } else {
            let local = convert(event.locationInWindow, from: nil)
            if bounds.insetBy(dx: -4, dy: -4).contains(local) {
                onClick?()
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current else { return }
        // Subtle soft drop shadow / hover halo without any black notch bar
        if hovered {
            NSColor.black.withAlphaComponent(0.22).setFill()
            NSBezierPath(ovalIn: bounds.insetBy(dx: 2, dy: 2)).fill()
        }
        guard musicHead.isHidden else { return }
        ctx.saveGraphicsState()
        ctx.imageInterpolation = .none
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.45)
        shadow.shadowBlurRadius = 3
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        shadow.set()

        let height: CGFloat = 17
        let width = height * headImage.size.width / max(headImage.size.height, 1)
        let rect = CGRect(x: (bounds.width - width) / 2, y: (bounds.height - height) / 2,
                          width: width, height: height)
        headImage.draw(in: rect, from: .zero, operation: .sourceOver, fraction: frogAway ? 0.55 : 1,
                       respectFlipped: true, hints: [.interpolation: NSImageInterpolation.none])
        ctx.restoreGraphicsState()
    }
}
