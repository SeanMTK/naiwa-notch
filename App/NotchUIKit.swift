import AppKit

/// Clean, clickable AppKit button rendered directly with CoreGraphics for crisp Retina aesthetics.
final class StyledPillButton: NSControl {
    enum IconKind {
        case none, clock, todo, bell, music, gear, backChevron, plus, close, play, pause
    }

    var titleText: String = "" { didSet { needsDisplay = true } }
    var iconKind: IconKind = .none { didSet { needsDisplay = true } }
    var bgColor: NSColor = .clear { didSet { needsDisplay = true } }
    var hoverBGColor: NSColor? { didSet { needsDisplay = true } }
    var borderColor: NSColor = .clear { didSet { needsDisplay = true } }
    var borderWidth: CGFloat = 1 { didSet { needsDisplay = true } }
    var shadowOffset: CGFloat = 0 { didSet { needsDisplay = true } }
    var textColor: NSColor = .white { didSet { needsDisplay = true } }
    override var font: NSFont? { didSet { needsDisplay = true } }
    var cornerRadius: CGFloat = 8 { didSet { needsDisplay = true } }
    var dotColor: NSColor? { didSet { needsDisplay = true } }
    var onClick: (() -> Void)?

    private var hovered = false { didSet { needsDisplay = true } }
    private var pressed = false { didSet { needsDisplay = true } }
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard tracking == nil else { return } // .inVisibleRect follows resizing and scrolling.
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func resetCursorRects() {
        if isEnabled { addCursorRect(bounds, cursor: .pointingHand) }
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false; pressed = false }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        pressed = true
    }

    override func mouseUp(with event: NSEvent) {
        let wasPressed = pressed
        pressed = false
        guard isEnabled, wasPressed else { return }
        let point = convert(event.locationInWindow, from: nil)
        if bounds.contains(point) {
            onClick?()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let inset = borderWidth / 2
        let rect = CGRect(x: inset, y: inset, width: max(0, bounds.width - 2 * inset - shadowOffset),
                          height: max(0, bounds.height - 2 * inset - shadowOffset))
        let path = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)
        if shadowOffset > 0 {
            borderColor.setFill()
            let shadow = rect.offsetBy(dx: shadowOffset, dy: shadowOffset)
            NSBezierPath(roundedRect: shadow, xRadius: cornerRadius, yRadius: cornerRadius).fill()
        }

        var fill = hovered ? (hoverBGColor ?? bgColor.blended(withFraction: 0.08, of: .white) ?? bgColor) : bgColor
        if pressed {
            fill = fill.blended(withFraction: 0.14, of: .black) ?? fill
        }
        if !isEnabled {
            fill = fill.withAlphaComponent(fill.alphaComponent * 0.45)
        }
        fill.setFill()
        path.fill()

        if borderColor.alphaComponent > 0 && borderWidth > 0 {
            borderColor.setStroke()
            path.lineWidth = borderWidth
            path.stroke()
        }

        let contentColor = isEnabled ? textColor : textColor.withAlphaComponent(0.45)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font ?? .systemFont(ofSize: 11.5, weight: .semibold),
            .foregroundColor: contentColor
        ]
        let titleSize = titleText.isEmpty ? .zero : (titleText as NSString).size(withAttributes: attrs)
        let hasIcon = iconKind != .none
        let hasDot = dotColor != nil
        let iconSide: CGFloat = iconKind == .backChevron ? 9 : 13
        let dotSide: CGFloat = 6

        var totalW: CGFloat = 0
        if hasDot { totalW += dotSide + (titleText.isEmpty ? 0 : 5) }
        if hasIcon { totalW += iconSide + (titleText.isEmpty ? 0 : 4) }
        totalW += titleSize.width

        var x = rect.midX - totalW / 2
        let midY = rect.midY

        if let dotColor {
            dotColor.setFill()
            NSBezierPath(ovalIn: CGRect(x: x, y: midY - dotSide / 2, width: dotSide, height: dotSide)).fill()
            x += dotSide + 5
        }

        if hasIcon {
            drawIcon(iconKind, in: CGRect(x: x, y: midY - iconSide / 2, width: iconSide, height: iconSide),
                     color: contentColor, ctx: ctx)
            x += iconSide + 4
        }

        if !titleText.isEmpty {
            let textRect = CGRect(x: x, y: midY - titleSize.height / 2 - 0.5, width: titleSize.width + 2, height: titleSize.height)
            (titleText as NSString).draw(in: textRect, withAttributes: attrs)
        }
    }

    func useOutline(_ palette: ThemePalette, darkRadius: CGFloat, paperWidth: CGFloat = 1.5,
                    paperShadow: CGFloat = 0) {
        cornerRadius = palette.isDark ? darkRadius : 0
        borderWidth = palette.isDark ? 1 : paperWidth
        shadowOffset = palette.isDark ? 0 : paperShadow
    }

    private func drawIcon(_ kind: IconKind, in rect: CGRect, color: NSColor, ctx: CGContext) {
        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setFillColor(color.cgColor)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        let cx = rect.midX, cy = rect.midY
        let r = min(rect.width, rect.height) / 2

        switch kind {
        case .clock:
            ctx.setLineWidth(1.4)
            ctx.strokeEllipse(in: CGRect(x: cx - r + 1.5, y: cy - r + 2.2, width: (r - 1.5) * 2, height: (r - 1.5) * 2))
            ctx.move(to: CGPoint(x: cx, y: cy - 1.8))
            ctx.addLine(to: CGPoint(x: cx, y: cy + 1.0))
            ctx.addLine(to: CGPoint(x: cx + 2.2, y: cy + 2.1))
            ctx.strokePath()
            ctx.move(to: CGPoint(x: cx - 1.8, y: rect.minY + 0.6))
            ctx.addLine(to: CGPoint(x: cx + 1.8, y: rect.minY + 0.6))
            ctx.strokePath()
        case .todo:
            ctx.setLineWidth(1.35)
            let box = NSBezierPath(roundedRect: rect.insetBy(dx: 1.4, dy: 1.4), xRadius: 2.5, yRadius: 2.5)
            color.setStroke()
            box.lineWidth = 1.35
            box.stroke()
            ctx.move(to: CGPoint(x: rect.minX + 3.8, y: cy + 0.2))
            ctx.addLine(to: CGPoint(x: cx - 0.5, y: cy + 2.2))
            ctx.addLine(to: CGPoint(x: rect.maxX - 3.6, y: cy - 2.0))
            ctx.strokePath()
        case .bell:
            ctx.setLineWidth(1.35)
            let bellPath = CGMutablePath()
            bellPath.move(to: CGPoint(x: rect.minX + 2.6, y: rect.maxY - 3.6))
            bellPath.addLine(to: CGPoint(x: rect.maxX - 2.6, y: rect.maxY - 3.6))
            bellPath.addCurve(to: CGPoint(x: cx + 3.3, y: cy - 1.2),
                              control1: CGPoint(x: rect.maxX - 3.1, y: rect.maxY - 5.2),
                              control2: CGPoint(x: cx + 3.3, y: cy + 1.0))
            bellPath.addArc(center: CGPoint(x: cx, y: cy - 1.0), radius: 3.3,
                            startAngle: 0, endAngle: .pi, clockwise: true)
            bellPath.addCurve(to: CGPoint(x: rect.minX + 2.6, y: rect.maxY - 3.6),
                              control1: CGPoint(x: cx - 3.3, y: cy + 1.0),
                              control2: CGPoint(x: rect.minX + 3.1, y: rect.maxY - 5.2))
            ctx.addPath(bellPath)
            ctx.strokePath()
            // Clapper dot & top stem
            ctx.move(to: CGPoint(x: cx, y: rect.minY + 1.1))
            ctx.addLine(to: CGPoint(x: cx, y: rect.minY + 2.2))
            ctx.strokePath()
            ctx.addArc(center: CGPoint(x: cx, y: rect.maxY - 2.0), radius: 1.1,
                       startAngle: 0, endAngle: .pi * 2, clockwise: false)
            ctx.fillPath()
        case .music:
            ctx.setLineWidth(1.5)
            for (x, y) in [(cx - 2.2, cy + 4), (cx + 4.8, cy + 2.5)] {
                ctx.fillEllipse(in: CGRect(x:x-3.9,y:y-1.6,width:4.6,height:3.5))
                ctx.move(to: CGPoint(x:x,y:y))
                ctx.addLine(to: CGPoint(x:x,y:y-8))
                ctx.strokePath()
            }
            ctx.setLineWidth(2.3)
            ctx.move(to: CGPoint(x:cx-2.2,y:cy-3.3))
            ctx.addLine(to: CGPoint(x:cx+4.8,y:cy-4.8))
            ctx.strokePath()
        case .gear:
            ctx.setLineWidth(1.3)
            ctx.strokeEllipse(in: CGRect(x: cx - 2.1, y: cy - 2.1, width: 4.2, height: 4.2))
            for i in 0..<8 {
                let angle = CGFloat(i) * .pi / 4
                let inner = CGPoint(x: cx + cos(angle) * 3.8, y: cy + sin(angle) * 3.8)
                let outer = CGPoint(x: cx + cos(angle) * 5.4, y: cy + sin(angle) * 5.4)
                ctx.move(to: inner)
                ctx.addLine(to: outer)
            }
            ctx.strokePath()
        case .backChevron:
            ctx.setLineWidth(1.5)
            ctx.move(to: CGPoint(x: rect.maxX - 2.4, y: rect.minY + 1.4))
            ctx.addLine(to: CGPoint(x: rect.minX + 2.4, y: cy))
            ctx.addLine(to: CGPoint(x: rect.maxX - 2.4, y: rect.maxY - 1.4))
            ctx.strokePath()
        case .plus:
            ctx.setLineWidth(1.6)
            ctx.move(to: CGPoint(x: cx, y: rect.minY + 2.5))
            ctx.addLine(to: CGPoint(x: cx, y: rect.maxY - 2.5))
            ctx.move(to: CGPoint(x: rect.minX + 2.5, y: cy))
            ctx.addLine(to: CGPoint(x: rect.maxX - 2.5, y: cy))
            ctx.strokePath()
        case .close:
            ctx.setLineWidth(1.5)
            ctx.move(to: CGPoint(x: rect.minX + 3, y: rect.minY + 3))
            ctx.addLine(to: CGPoint(x: rect.maxX - 3, y: rect.maxY - 3))
            ctx.move(to: CGPoint(x: rect.maxX - 3, y: rect.minY + 3))
            ctx.addLine(to: CGPoint(x: rect.minX + 3, y: rect.maxY - 3))
            ctx.strokePath()
        case .play:
            ctx.move(to: CGPoint(x: rect.minX + 3.5, y: rect.minY + 2.2))
            ctx.addLine(to: CGPoint(x: rect.maxX - 2.2, y: cy))
            ctx.addLine(to: CGPoint(x: rect.minX + 3.5, y: rect.maxY - 2.2))
            ctx.closePath()
            ctx.fillPath()
        case .pause:
            ctx.fill(CGRect(x: cx - 3.6, y: rect.minY + 2.5, width: 2.4, height: rect.height - 5))
            ctx.fill(CGRect(x: cx + 1.2, y: rect.minY + 2.5, width: 2.4, height: rect.height - 5))
        case .none:
            break
        }
        ctx.restoreGState()
    }
}

/// Compact pill toggle switch for Settings and Focus overtime flow.
final class CompactToggleSwitch: NSControl {
    var isOn: Bool = false { didSet { needsDisplay = true } }
    var onColor: NSColor = .hex(0xF4C858) { didSet { needsDisplay = true } }
    var offColor: NSColor = .hex(0x33302A) { didSet { needsDisplay = true } }
    var knobOnColor: NSColor = .hex(0x161513) { didSet { needsDisplay = true } }
    var knobOffColor: NSColor = .hex(0x968F82) { didSet { needsDisplay = true } }
    var trackBorder: NSColor? { didSet { needsDisplay = true } }
    var onToggle: ((Bool) -> Void)?

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

    override func mouseDown(with event: NSEvent) {
        isOn.toggle()
        onToggle?(isOn)
    }

    override func draw(_ dirtyRect: NSRect) {
        let trackRect = CGRect(x: 0, y: (bounds.height - 16) / 2, width: 28, height: 16)
        (isOn ? onColor : offColor).setFill()
        NSBezierPath(roundedRect: trackRect, xRadius: 8, yRadius: 8).fill()

        if let trackBorder {
            let border = NSBezierPath(roundedRect: trackRect.insetBy(dx: 0.75, dy: 0.75), xRadius: 7, yRadius: 7)
            trackBorder.setStroke()
            border.lineWidth = 1.5
            border.stroke()
        }
        let knobSize: CGFloat = trackBorder == nil ? 12 : 9
        let knobInset: CGFloat = trackBorder == nil ? 2 : 3.5
        let knobX = isOn ? trackRect.maxX - knobSize - knobInset : trackRect.minX + knobInset
        let knobRect = CGRect(x: knobX, y: trackRect.midY - knobSize / 2, width: knobSize, height: knobSize)
        (isOn ? knobOnColor : knobOffColor).setFill()
        NSBezierPath(ovalIn: knobRect).fill()
    }
}

/// TextField that notifies NotchController when editing starts/ends so Chinese IME & keyboard focus work smoothly
/// without triggering hover-out panel collapse.
final class NotchTextField: NSTextField, NSTextFieldDelegate {
    var onRequestFocus: (() -> Void)?
    var onEditingChanged: ((Bool) -> Void)?
    var onSubmit: ((String) -> Void)?
    var onCancelEdit: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        isBezeled = false
        drawsBackground = false
        focusRingType = .none
        lineBreakMode = .byTruncatingTail
        usesSingleLineMode = true
        delegate = self
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        onRequestFocus?()
        super.mouseDown(with: event)
    }

    override func becomeFirstResponder() -> Bool {
        onRequestFocus?()
        let ok = super.becomeFirstResponder()
        if ok { onEditingChanged?(true) }
        return ok
    }

    func controlTextDidBeginEditing(_ obj: Notification) {
        onEditingChanged?(true)
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        onEditingChanged?(false)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            onSubmit?(stringValue)
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            window?.makeFirstResponder(nil)
            onEditingChanged?(false)
            onCancelEdit?()
            return true
        }
        return false
    }
}

/// Flipped NSView container for predictable top-down layout.
class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Invisible full-area button for transparent hit targets.
final class ClearActionButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func draw(_ dirtyRect: NSRect) {}
    override func resetCursorRects() {
        if isEnabled { addCursorRect(bounds, cursor: .pointingHand) }
    }
}

extension StyledPillButton {
    func style(_ theme: AppTheme, primary: Bool = false, size: CGFloat = 10) {
        let p = theme.palette
        font = .systemFont(ofSize: size, weight: .semibold)
        bgColor = primary ? p.focusAccent : p.cardBG
        textColor = primary ? p.focusButtonText : p.primaryText
        borderColor = primary ? p.focusAccentBorder : p.border
        hoverBGColor = primary ? p.focusAccentDeep : p.cardHoverBG
        useOutline(p, darkRadius: 6, paperWidth: 1.3, paperShadow: primary ? 1 : 0)
    }
}

func drawPanelLabel(_ text: String, in rect: CGRect, color: NSColor, size: CGFloat = 11,
                   weight: NSFont.Weight = .medium, center: Bool = false) {
    let style = NSMutableParagraphStyle()
    style.alignment = center ? .center : .left
    style.lineBreakMode = .byTruncatingTail
    let font = NSFont.systemFont(ofSize: size, weight: weight)
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: style]
    (text as NSString).draw(in: rect, withAttributes: attrs)
}
