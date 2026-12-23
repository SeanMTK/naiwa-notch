import AppKit
import Carbon.HIToolbox

/// The transparent area passes through to other apps. Only the frog handles clicks.
final class StageOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    private let stage: StageCanvas
    private var gesture = ReturnGesture()
    private var hotKeys: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private var escapeTimer: Timer?
    private var fallbackBindings: [(UInt32, UInt32)] = []
    private var show = BreakoutShow()
    private var animation: Timer?
    private var start: TimeInterval = 0
    private var sound: KnockSound?
    private var preview = false
    private var elapsed: TimeInterval { ProcessInfo.processInfo.systemUptime - start }
    var onFrame: ((BreakoutFrame) -> Void)?
    var onFinished: (() -> Void)?

    init(screen: NSScreen, geometry: BreakoutStage) {
        stage = StageCanvas(geometry:geometry)
        super.init(contentRect:screen.frame, styleMask:[.borderless,.nonactivatingPanel], backing:.buffered, defer:false)
        setFrame(screen.frame,display:false)
        contentView = stage
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces,.stationary,.fullScreenAuxiliary,.ignoresCycle]
        level = NSWindow.Level(rawValue:NSWindow.Level.mainMenu.rawValue + 4)
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        acceptsMouseMovedEvents = true
        stage.onClick = { [weak self] in self?.requestReturn() }
    }

    func begin(preview: Bool, muted: Bool, dismissBindings: [(UInt32, UInt32)] = [(UInt32(kVK_Escape), 0)]) {
        self.preview = preview
        if !muted { sound = KnockSound() }
        installDismissKeys(dismissBindings)
        start = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0/30, repeats:true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                self.tick()
            }
        }
        animation = timer
        RunLoop.main.add(timer, forMode:.common)
        tick()
    }

    func requestReturn() {
        show.requestReturn(at:elapsed)
        sound?.stop()
        sound = nil
    }

    private func tick() {
        let time = elapsed
        if preview && time >= BreakoutShow.previewEnd { show.requestReturn(at:BreakoutShow.previewEnd) }
        let frame = show.frame(at:time, stage:stage.geometry)
        if frame.finished { onFinished?(); return }
        onFrame?(frame)
        if frame.usesOverlay {
            stage.update(frame)
            if !isVisible { orderFrontRegardless() }
            updateHit(at:NSEvent.mouseLocation)
        } else if isVisible {
            orderOut(nil)
            ignoresMouseEvents = true
        }
        if let cue = show.sound(at:time, muted:sound == nil) { sound?.play(cue) }
    }

    func finish() {
        for hotKey in hotKeys { UnregisterEventHotKey(hotKey) }
        hotKeys.removeAll()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
        escapeTimer?.invalidate()
        escapeTimer = nil
        fallbackBindings.removeAll()
        animation?.invalidate()
        animation = nil
        sound?.stop()
        sound = nil
        onFrame = nil
        onFinished = nil
        orderOut(nil)
        close()
    }

    func pointerMoved(to point: CGPoint, time: TimeInterval) {
        updateHit(at:point)
        if gesture.moved(at:time) { requestReturn() }
    }

    func updateHit(at point: CGPoint) {
        let local = CGPoint(x:point.x-frame.minX, y:frame.maxY-point.y)
        let pass = !stage.hits(local)
        if pass != ignoresMouseEvents { ignoresMouseEvents = pass }
    }

    private func installDismissKeys(_ bindings: [(UInt32, UInt32)]) {
        guard !bindings.isEmpty else { return }
        var event = EventTypeSpec(eventClass:OSType(kEventClassKeyboard), eventKind:UInt32(kEventHotKeyPressed))
        let target = GetApplicationEventTarget()
        let installed = InstallEventHandler(target, { _, event, context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                key.signature == 0x4e414946 else { return OSStatus(eventNotHandledErr) }
            let panel = Unmanaged<StageOverlayPanel>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { [weak panel] in panel?.requestReturn() }
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
        var uncaptured: [(UInt32, UInt32)] = []
        if installed == noErr {
            for (idx, binding) in bindings.enumerated() {
                var ref: EventHotKeyRef?
                let id = EventHotKeyID(signature: 0x4e414946, id: UInt32(idx + 1))
                if RegisterEventHotKey(binding.0, binding.1, id, target, 0, &ref) == noErr, let ref {
                    hotKeys.append(ref)
                } else {
                    uncaptured.append(binding)
                }
            }
        } else {
            uncaptured = bindings
        }
        if !uncaptured.isEmpty {
            fallbackBindings = uncaptured
            // Fallback when another application has already registered the key.
            escapeTimer = Timer.scheduledTimer(withTimeInterval:0.03,repeats:true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let flags = NSEvent.modifierFlags
                    var carbonMask: UInt32 = 0
                    if flags.contains(.command) { carbonMask |= UInt32(cmdKey) }
                    if flags.contains(.option) { carbonMask |= UInt32(optionKey) }
                    if flags.contains(.control) { carbonMask |= UInt32(controlKey) }
                    if flags.contains(.shift) { carbonMask |= UInt32(shiftKey) }
                    for binding in self.fallbackBindings {
                        guard CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(binding.0)) else { continue }
                        if binding.1 == 0 ? (carbonMask == 0) : (carbonMask == binding.1) {
                            self.requestReturn()
                            return
                        }
                    }
                }
            }
        }
    }
}

final class StageCanvas: FlippedView {
    let geometry: BreakoutStage
    private var drawing: BreakoutDrawing?
    var onClick: (() -> Void)?

    init(geometry: BreakoutStage) {
        self.geometry = geometry
        super.init(frame:CGRect(origin:.zero,size:geometry.size))
        setAccessibilityLabel(tr("点击奶蛙，结束久置提醒", "Click Naifrog to dismiss the idle alert"))
    }
    required init?(coder:NSCoder) { nil }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    override func mouseDown(with event:NSEvent) {
        if hits(convert(event.locationInWindow,from:nil)) { onClick?() }
    }

    func hits(_ point: CGPoint) -> Bool { drawing?.hits(point) == true }

    func update(_ frame: BreakoutFrame) {
        let previous = drawing?.damage ?? .null
        let next = BreakoutDrawing(frame)
        drawing = next
        setNeedsDisplay(previous.union(next.damage))
    }

    override func draw(_ dirtyRect:NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.clear(dirtyRect)
        drawing?.draw(in:context, bounds:bounds)
    }

    static func bubble(_ text: String, near box:CGRect, in bounds:CGRect) {
        let size = min(32,max(14,box.height*0.042))
        let font = NSFont.systemFont(ofSize:size,weight:.heavy)
        let attrs: [NSAttributedString.Key:Any] = [.font:font,.foregroundColor:PaperAppearance.ink]
        let extent = (text as NSString).size(withAttributes:attrs)
        let width = extent.width + size * 1.7
        let height = extent.height + size
        let x = min(bounds.width-width-18,box.midX+box.width*0.29)
        let bubble = CGRect(x:max(10,x),y:max(10,box.minY + box.height*0.055),width:width,height:height)
        let radius = size*0.55
        let shape = NSBezierPath(roundedRect:bubble,xRadius:radius,yRadius:radius)
        let tip = CGPoint(x:bubble.minX+size*0.4,y:bubble.maxY+size*0.68)
        func tail(_ inset: CGFloat) -> NSBezierPath {
            let tail = NSBezierPath()
            tail.move(to:CGPoint(x:bubble.minX+size*0.8,y:bubble.maxY-inset))
            tail.line(to:tip)
            tail.line(to:CGPoint(x:bubble.minX+size*1.65,y:bubble.maxY-inset))
            return tail
        }
        let ctx = NSGraphicsContext.current?.cgContext
        ctx?.saveGState()
        ctx?.translateBy(x:4,y:5)
        PaperAppearance.ink.setFill()
        shape.fill()
        tail(0).fill()
        ctx?.restoreGState()
        PaperAppearance.surface.setFill()
        shape.fill()
        PaperAppearance.ink.setStroke()
        shape.lineWidth = max(2,size*0.11)
        shape.stroke()
        tail(3).fill()
        let border = tail(0)
        border.lineWidth = shape.lineWidth
        border.lineJoinStyle = .round
        border.stroke()
        (text as NSString).draw(at:CGPoint(x:bubble.midX-extent.width/2,y:bubble.midY-extent.height/2),withAttributes:attrs)
    }
}
