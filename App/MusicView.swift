import AppKit
import QuartzCore

final class MusicView: FlippedView {
    var onAction: ((MusicAction) -> Void)?
    var onOpen: ((MusicPlayer) -> Void)?
    var onVisibility: ((Bool) -> Void)?
    var onDragging: ((Bool) -> Void)?
    var theme = AppTheme.cozyRoom { didSet { configure() } }
    var visible = false {
        didSet {
            guard visible != oldValue else { return }
            if !visible { cancelDrag() }
            onVisibility?(visible)
            refreshMotion()
        }
    }

    private let coverButton = ClearActionButton()
    private let controls = [MusicAction.shuffle, .previous, .toggle, .next, .cycle].map(MusicButton.init)
    private let launchers = MusicPlayer.allCases.map { _ in StyledPillButton() }
    private var cover: NSImage?
    private var track: MusicTrack?
    private var hint: String?
    private var timer: Timer?
    private var start = CACurrentMediaTime()
    private var transition = CACurrentMediaTime()
    private var fromLevel = 0.0
    private var reduced = false
    private var scrub: Double?
    private var scrollTitle = false
    private var titleSize: CGFloat { min(24, floor(bounds.height * 0.108)) }
    private var titleFrame: CGRect {
        let x = coverFrame.maxX + 20
        return CGRect(x:x, y:coverFrame.midY-14, width:bounds.width-x-margin, height:30)
    }
    private var isPlaying: Bool { track?.playing == true }
    private var level: Double {
        if reduced { return 0 }
        let u = min(1, (CACurrentMediaTime() - transition) / 0.38)
        return fromLevel + ((isPlaying ? 1 : 0) - fromLevel) * (1 - pow(1 - u, 3))
    }
    private var ink: NSColor { theme.palette.primaryText }
    private var margin: CGFloat { (bounds.width * 0.045).rounded() }
    private var lineY: CGFloat { (bounds.height * 0.524).rounded() }
    private var rail: CGRect {
        CGRect(x: margin + 44, y: lineY - 12, width: max(1, bounds.width - 2 * margin - 88), height: 24)
    }
    private var coverFrame: CGRect {
        let side = floor(bounds.height * 0.38)
        return CGRect(x: margin, y: track == nil ? (bounds.height - side) / 2 - 9 : 10, width: side, height: side)
    }

    init() {
        super.init(frame: .zero)
        coverButton.target = self
        coverButton.action = #selector(openPlayer)
        addSubview(coverButton)
        for button in controls {
            button.target = self
            button.action = #selector(control(_:))
            addSubview(button)
        }
        for (player, button) in zip(MusicPlayer.allCases, launchers) {
            button.titleText = player.name
            button.onClick = { [weak self] in self?.onOpen?(player) }
            addSubview(button)
        }
        configure()
    }

    required init?(coder: NSCoder) { nil }

    func update(_ newTrack: MusicTrack?, hint: String? = nil) {
        if newTrack?.sameSong(as: track) != true || newTrack?.supports(.seek(0)) != true && scrub != nil {
            start = CACurrentMediaTime()
            cancelDrag()
        }
        if newTrack?.artwork != track?.artwork { cover = newTrack?.artwork.flatMap(NSImage.init(data:)) }
        if isPlaying != (newTrack?.playing == true) {
            fromLevel = level
            transition = CACurrentMediaTime()
        }
        track = newTrack
        self.hint = hint
        configure()
        refreshMotion()
    }

    private func configure() {
        coverButton.isHidden = track == nil
        coverButton.toolTip = tr("打开", "Open") + (track?.player.name ?? "")
        coverButton.setAccessibilityLabel(coverButton.toolTip)
        for button in controls {
            button.isHidden = track == nil
            if let track { button.configure(track, theme: theme) }
        }
        for (player, button) in zip(MusicPlayer.allCases, launchers) {
            button.isHidden = track != nil
            button.style(theme, primary: player == .apple, size: 11)
        }
        needsLayout = true
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
    }

    @objc private func openPlayer() { if let track { onOpen?(track.player) } }
    @objc private func control(_ sender: MusicButton) {
        if sender.isEnabled { onAction?(sender.command) }
    }

    override func layout() {
        super.layout()
        coverButton.frame = coverFrame
        let title = (track?.title ?? "") as NSString
        let width = title.size(withAttributes:[.font:NSFont.systemFont(ofSize:titleSize, weight:.heavy)]).width
        let shouldScroll = width > titleFrame.width
        if shouldScroll != scrollTitle {
            scrollTitle = shouldScroll
            refreshMotion()
        }
        var x = coverFrame.maxX + 20
        for (i, button) in launchers.enumerated() {
            button.frame = CGRect(x: x, y: coverFrame.midY + 18, width: [94, 86, 74][i], height: 26)
            x = button.frame.maxX + 8
        }
        let cy = (bounds.height * 0.72).rounded()
        for (index, button) in controls.enumerated() {
            let size: CGFloat = index == 2 ? min(44, floor(bounds.height * 0.2)) : 32
            button.frame = CGRect(x: bounds.midX + CGFloat(index - 2) * 49 - size / 2, y: cy - size / 2,
                                  width: size, height: size)
        }
    }

    func refreshMotion() {
        timer?.invalidate()
        timer = nil
        reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        needsDisplay = true
        let marquee = scrollTitle && !reduced
        guard visible, track != nil, isPlaying || level > 0 || marquee else { return }
        let settleUntil = transition + 0.46
        let timer = Timer(timeInterval: reduced ? 1 : 1.0 / 24, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                if marquee { self.setNeedsDisplay(self.titleFrame) }
                if self.isPlaying || CACurrentMediaTime() <= settleUntil {
                    let y = self.lineY - 12
                    self.setNeedsDisplay(CGRect(x:0,y:y,width:self.bounds.width,height:self.bounds.height-y))
                }
                if !self.isPlaying && self.level == 0 {
                    if !marquee { timer.invalidate() }
                }
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() {
        if track?.supports(.seek(0)) == true { addCursorRect(rail, cursor: .pointingHand) }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard track?.supports(.seek(0)) == true, rail.contains(point) else { return }
        onDragging?(true)
        mouseDragged(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let track, scrub != nil || event.type == .leftMouseDown else { return }
        let x = convert(event.locationInWindow, from: nil).x
        scrub = track.duration * max(0, min(1, (x - rail.minX) / rail.width))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard scrub != nil else { return }
        mouseDragged(with: event)
        if let scrub { onAction?(.seek(scrub)) }
        cancelDrag()
    }

    private func cancelDrag() {
        if scrub != nil { scrub = nil; onDragging?(false); needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        let p = theme.palette
        if p.isDark { p.canvasBG.setFill(); bounds.fill() } else { PaperAppearance.draw(in: bounds) }
        if dirtyRect.intersects(coverFrame.insetBy(dx:-4, dy:-4)) { drawCover() }
        if let track, dirtyRect.minY > coverFrame.maxY {
            drawTimeline(track)
            drawBars()
            return
        }
        let x = coverFrame.maxX + 20, width = bounds.width - x - margin
        let cy = coverFrame.midY
        guard let track else {
            drawPanelLabel(tr("放首歌吧", "Play something"), in: CGRect(x:x, y:cy-39, width:width, height:28),
                           color:ink, size:20, weight:.heavy)
            drawPanelLabel(hint ?? tr("在播放器里开始播放，这里就会显示歌曲和控制键。", "Start music in a player to see the track and controls here."),
                           in: CGRect(x:x, y:cy-8, width:width, height:20), color:p.secondaryText, size:11.5)
            drawBars()
            return
        }

        let badge = CGRect(x: x, y: coverFrame.minY + 1, width: track.player == .apple ? 80 : 72, height: 18)
        p.focusAccent.setFill()
        badge.fill()
        drawPanelLabel(track.player.name, in: badge.offsetBy(dx:0,dy:2), color:p.focusButtonText,
                       size:10.5, weight:.bold, center:true)
        if let hint {
            drawPanelLabel(hint, in: CGRect(x:badge.maxX+8,y:badge.minY+1,width:width-badge.width-8,height:17),
                           color:p.dangerText, size:10)
        }
        drawTitle(track.title, in: titleFrame)
        let subtitle = [track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " · ")
        drawPanelLabel(subtitle, in: CGRect(x:x,y:coverFrame.maxY-19,width:width,height:19),
                       color:p.secondaryText, size:13, weight:.semibold)
        drawTimeline(track)
        drawBars()
    }

    private func drawTitle(_ title: String, in rect: CGRect) {
        let size = titleSize
        let attrs: [NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:size, weight:.heavy),
                                                  .foregroundColor:ink]
        let text = title as NSString
        let overflow = text.size(withAttributes: attrs).width - rect.width
        if overflow <= 0 || reduced {
            drawPanelLabel(title, in:rect, color:ink, size:size, weight:.heavy)
            return
        }
        let leg = overflow / 31 + 1.6
        let offset = (CACurrentMediaTime() - start).truncatingRemainder(dividingBy: 2 * leg)
        let distance = min(overflow, max(0, (leg - abs(offset - leg) - 0.8) * 31))
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect:rect).addClip()
        text.draw(at: CGPoint(x:rect.minX-distance,y:rect.minY), withAttributes:attrs)
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawCover() {
        let box = coverFrame
        if !theme.palette.isDark { ink.setFill(); box.offsetBy(dx:3, dy:3).fill() }
        if let cover, min(cover.size.width, cover.size.height) > 0 {
            let side = min(cover.size.width, cover.size.height)
            let crop = CGRect(x:(cover.size.width-side)/2,y:(cover.size.height-side)/2,width:side,height:side)
            cover.draw(in:box, from:crop, operation:.sourceOver, fraction:1, respectFlipped:true, hints:nil)
        } else {
            PaperAppearance.yellow.setFill()
            box.fill()
            PaperAppearance.ink.setFill()
            NSBezierPath(ovalIn:box.insetBy(dx:6,dy:6)).fill()
            NSColor.white.withAlphaComponent(0.21).setStroke()
            for inset in [10.0, 14, 18] { NSBezierPath(ovalIn:box.insetBy(dx:inset, dy:inset)).stroke() }
            NSColor.hex(0xF58E65).setFill()
            NSBezierPath(ovalIn: CGRect(x:box.midX-11,y:box.midY-11,width:22,height:22)).fill()
            PaperAppearance.surface.setFill()
            NSBezierPath(ovalIn: CGRect(x:box.midX-3,y:box.midY-3,width:6,height:6)).fill()
        }
        let frame = NSBezierPath(rect:box)
        frame.lineWidth = 2
        theme.palette.border.setStroke()
        frame.stroke()
    }

    private func drawTimeline(_ song: MusicTrack) {
        let current = scrub ?? song.position(at: Date())
        let fraction = song.duration > 0 ? current / song.duration : 0
        let x = rail.minX + fraction * rail.width
        let attrs: [NSAttributedString.Key:Any] = [
            .font:NSFont.monospacedDigitSystemFont(ofSize:11, weight:.semibold), .foregroundColor:ink
        ]
        func format(_ seconds: Double) -> String {
            let t = Int(min(864000, max(0, seconds)))
            return String(format:"%d:%02d", t / 60, t % 60)
        }
        (format(current) as NSString).draw(at:CGPoint(x:margin,y:lineY-7),withAttributes:attrs)
        let left = song.duration > 0 ? "−" + format(ceil(song.duration-current)) : "–:––"
        (left as NSString).draw(at:CGPoint(x:rail.maxX+7,y:lineY-7),withAttributes:attrs)
        let rest = NSBezierPath()
        rest.move(to: CGPoint(x:x,y:lineY))
        rest.line(to: CGPoint(x:rail.maxX,y:lineY))
        rest.lineWidth = 2
        rest.setLineDash([3,4], count:2, phase:0)
        ink.withAlphaComponent(0.32).setStroke()
        rest.stroke()
        let wave = NSBezierPath()
        wave.move(to:CGPoint(x:rail.minX,y:lineY))
        let amplitude = level * 4.5
        let phase = CACurrentMediaTime() * 2.8
        for i in stride(from:rail.minX, to:x, by:1) {
            let taper = min(1, (i-rail.minX)/5, (x-i)/5)
            wave.line(to:CGPoint(x:i,y:lineY + amplitude * taper * sin((i-rail.minX)*0.28 - phase)))
        }
        wave.line(to:CGPoint(x:x,y:lineY))
        wave.lineWidth = 2.9
        wave.lineJoinStyle = .round
        ink.setStroke()
        wave.stroke()
        if song.supports(.seek(0)) {
            let thumb = NSBezierPath(roundedRect:CGRect(x:x-3.5,y:lineY-9,width:7,height:18),xRadius:2,yRadius:2)
            thumb.lineWidth = 1.2
            theme.palette.focusAccent.setFill()
            thumb.fill()
            PaperAppearance.ink.setStroke()
            thumb.stroke()
        }
    }

    private func drawBars() {
        let time = CACurrentMediaTime() - start
        let count = Int((bounds.width - 2 * margin) / 5)
        let amplitude = level * bounds.height * 0.057
        let path = NSBezierPath()
        for i in 0...count {
            let t = Double(i) / Double(count)
            let x = margin + t * (bounds.width - 2 * margin)
            let beat = 0.52 + 0.24 * sin(t * 37 + time * 4) + 0.20 * cos(t * 61 - time * 2.3)
            let h = 1.2 + min(1,t*10,(1-t)*10) * amplitude * beat
            let y = floor(bounds.height * 0.905)
            path.move(to:CGPoint(x:x,y:y-h))
            path.line(to:CGPoint(x:x,y:y+h))
        }
        path.lineWidth = 2.2
        path.lineCapStyle = .round
        ink.withAlphaComponent(track == nil ? 0.24 : 0.88).setStroke()
        path.stroke()
    }
}

private final class MusicButton: NSButton {
    let command: MusicAction
    private var active = false
    private var theme = AppTheme.cozyRoom
    init(_ command: MusicAction) {
        self.command = command
        super.init(frame:.zero)
        title = ""
        isBordered = false
        setButtonType(.momentaryChange)
        addTrackingArea(NSTrackingArea(rect:.zero, options:[.inVisibleRect,.activeAlways,.mouseEnteredAndExited],
                                       owner:self, userInfo:nil))
    }

    required init?(coder:NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    override func resetCursorRects() { if isEnabled { addCursorRect(bounds,cursor:.pointingHand) } }
    private var hovered = false { didSet { needsDisplay = true } }
    private var pressed = false { didSet { needsDisplay = true } }
    override func mouseEntered(with event:NSEvent) { hovered = true }
    override func mouseExited(with event:NSEvent) { hovered = false; pressed = false }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        pressed = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard isEnabled else { return }
        let point = convert(event.locationInWindow, from: nil)
        pressed = bounds.contains(point)
    }

    override func mouseUp(with event: NSEvent) {
        let wasPressed = pressed
        pressed = false
        guard isEnabled, wasPressed else { return }
        let point = convert(event.locationInWindow, from: nil)
        if bounds.contains(point) {
            sendAction(action, to: target)
        }
    }

    func configure(_ song:MusicTrack, theme:AppTheme) {
        self.theme = theme
        let symbol: String
        switch command {
        case .toggle: symbol = song.playing ? "pause.fill" : "play.fill"; toolTip = song.playing ? tr("暂停", "Pause") : tr("播放", "Play")
        case .previous: symbol = "backward.end.fill"; toolTip = tr("上一首", "Previous")
        case .next: symbol = "forward.end.fill"; toolTip = tr("下一首", "Next")
        case .shuffle: symbol = "shuffle"; active = song.shuffled; toolTip = active ? tr("关闭随机播放", "Turn shuffle off") : tr("随机播放", "Shuffle")
        case .cycle:
            symbol = song.loop == .one ? "repeat.1" : "repeat"
            active = song.loop != .off
            toolTip = song.loop == .one ? tr("关闭循环", "Turn repeat off") : (active ? tr("单曲循环", "Repeat one") : tr("列表循环", "Repeat all"))
        case .seek: return
        }
        isEnabled = song.supports(command)
        if !isEnabled { toolTip = nil }
        setAccessibilityLabel(toolTip)
        let color = command == .toggle ? theme.palette.canvasBG : theme.palette.primaryText
        let config = NSImage.SymbolConfiguration(pointSize: command == .toggle ? 17 : 14, weight:.bold)
            .applying(.init(paletteColors:[color]))
        image = NSImage(systemSymbolName:symbol,accessibilityDescription:toolTip)?.withSymbolConfiguration(config)
        needsDisplay = true
    }

    override func draw(_ dirtyRect:NSRect) {
        let p = theme.palette
        let highlight = isEnabled && (hovered || pressed || isHighlighted)
        if command == .toggle {
            let fill = pressed ? p.primaryText.withAlphaComponent(0.72) : (highlight ? p.secondaryText : p.primaryText)
            fill.setFill()
            NSBezierPath(ovalIn:bounds).fill()
        } else if active || highlight {
            (active ? p.focusAccentSoft : p.cardHoverBG).setFill()
            NSBezierPath(roundedRect:bounds.insetBy(dx:1,dy:3),xRadius:p.isDark ? 6 : 0,yRadius:p.isDark ? 6 : 0).fill()
            if active {
                p.focusAccent.setFill()
                CGRect(x:bounds.midX-7,y:bounds.maxY-4,width:14,height:3).fill()
            }
        }
        guard let image else { return }
        let box = CGRect(x:bounds.midX-image.size.width/2,y:bounds.midY-image.size.height/2,
                         width:image.size.width,height:image.size.height)
        image.draw(in:box,from:.zero,operation:.sourceOver,fraction:isEnabled ? 1 : 0.24,respectFlipped:true,hints:nil)
    }
}

/// A separate, tiny backing layer keeps the focus ring and the hidden room out of animation redraws.
final class MusicHeadView: FlippedView {
    private let head: NSImage
    private let replacement = Bundle.main.image(forResource: "MusicHead")
    private var playing: Bool?
    private var timer: Timer?
    private var baseAngle = 0.0
    private var changed = CACurrentMediaTime()
    var collapsed = true { didSet { if oldValue != collapsed { refreshMotion() } } }

    init(head: NSImage) {
        self.head = head
        super.init(frame:.zero)
        wantsLayer = true
        isHidden = true
    }
    required init?(coder:NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private var angle: Double {
        let t = CACurrentMediaTime() - changed
        let u = min(1,t/0.42)
        // Integral of a linearly decreasing angular speed after pausing.
        return baseAngle + (playing == true ? t : 0.42 * (u - u*u/2)) * .pi / 3
    }

    func setState(_ state: Bool?) {
        guard state != playing else { return }
        baseAngle = playing == nil || state == nil ? 0 : angle
        changed = CACurrentMediaTime()
        playing = state
        isHidden = state == nil
        refreshMotion()
    }

    func refreshMotion() {
        timer?.invalidate()
        timer = nil
        needsDisplay = true
        guard collapsed, !isHidden, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              playing == true || CACurrentMediaTime() - changed < 0.42 else { return }
        let timer = Timer(timeInterval:1/24, repeats:true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                self.needsDisplay = true
                if self.playing != true && CACurrentMediaTime() - self.changed >= 0.42 { timer.invalidate() }
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode:.common)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x:bounds.midX,y:bounds.midY)
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { ctx.rotate(by:angle) }
        ctx.scaleBy(x:bounds.width/29,y:bounds.height/29)
        if let replacement {
            replacement.draw(in:CGRect(x:-14,y:-14,width:28,height:28),from:.zero,operation:.sourceOver,
                             fraction:1,respectFlipped:true,hints:nil)
            return
        }
        let band = NSBezierPath()
        band.move(to:CGPoint(x:-11.5,y:2))
        band.curve(to:CGPoint(x:11.5,y:2),controlPoint1:CGPoint(x:-12,y:-16),controlPoint2:CGPoint(x:12,y:-16))
        NSColor.hex(0xFAE9CE).setStroke()
        band.lineWidth = 1.8
        band.stroke()
        head.draw(in:CGRect(x:-11.5,y:-5.5,width:23,height:14),from:.zero,operation:.sourceOver,
                  fraction:1,respectFlipped:true,hints:[.interpolation:NSImageInterpolation.none])
        for x in [-11.0,11.0] {
            let ear = NSBezierPath(roundedRect:CGRect(x:x-2,y:-2,width:4,height:8),xRadius:1.5,yRadius:1.5)
            NSColor.hex(0xFF9863).setFill()
            ear.fill()
            NSColor.hex(0x573529).setStroke()
            ear.lineWidth = 0.8
            ear.stroke()
        }
    }
}
