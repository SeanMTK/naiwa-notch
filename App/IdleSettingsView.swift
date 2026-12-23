import AppKit

final class IdleSettingsView: FlippedView {
    var onPreview: (() -> Bool)?
    private let preview = StyledPillButton()
    private var previewBlocked = false
    var away = false {
        didSet {
            previewBlocked = false
            preview.isEnabled = !away
            preview.alphaValue = away ? 0.45 : 1
            needsDisplay = true
        }
    }
    var changed: ((IdlePreferences) -> Void)?
    var requestFocus: (() -> Void)?
    var editingChanged: ((Bool) -> Void)?
    private var prefs = IdlePreferences()
    private var theme = AppTheme.cozyRoom
    private let switches = (0..<5).map { _ in CompactToggleSwitch() }
    private let presets = [3, 5, 10, 15, 30]
    private let buttons = (0..<7).map { _ in StyledPillButton() }
    private let fields = (0..<3).map { _ in NotchTextField() }
    private let keys: [WritableKeyPath<IdlePreferences, Bool>] = [\.enabled, \.resetOnKeyboard, \.sleepProtection, \.muteKnocks, \.automaticSleep]

    override init(frame: NSRect) {
        super.init(frame:frame)
        for (i, toggle) in switches.enumerated() {
            toggle.onToggle = { [weak self] value in
                guard let self else { return }
                self.prefs[keyPath:self.keys[i]] = value
                self.commit()
            }
            toggle.setAccessibilityLabel([tr("久置提醒", "Idle alert"),tr("键盘输入重置计时", "Typing resets timer"),tr("睡眠时段免打扰", "Quiet hours"),tr("敲玻璃静音", "Mute knocks"),tr("奶蛙自动作息", "Auto bedtime")][i])
            addSubview(toggle)
        }
        for (i, button) in buttons.enumerated() {
            button.titleText = i < 5 ? "\(presets[i])" : (i == 5 ? "−" : "+")
            button.onClick = { [weak self] in
                guard let self else { return }
                self.prefs.minutes = i < 5 ? self.presets[i] : max(1, min(1440, self.prefs.minutes + (i == 5 ? -1 : 1)))
                self.commit()
            }
            addSubview(button)
        }
        for (i, field) in fields.enumerated() {
            field.setAccessibilityLabel([tr("静止分钟数", "Idle minutes"),tr("免打扰开始时间", "Quiet hours start"),tr("免打扰结束时间", "Quiet hours end")][i])
            field.alignment = .center
            field.font = .monospacedDigitSystemFont(ofSize:13, weight:.bold)
            field.onRequestFocus = { [weak self] in self?.requestFocus?() }
            field.onEditingChanged = { [weak self] editing in
                if !editing { self?.submit(i) }
                self?.editingChanged?(editing)
            }
            field.onSubmit = { [weak self] _ in self?.window?.makeFirstResponder(nil) }
            field.onCancelEdit = { [weak self] in self?.restoreFields() }
            addSubview(field)
        }
        preview.titleText = tr("试播一次", "Preview")
        preview.setAccessibilityLabel(tr("试播一次久置提醒", "Preview the idle alert"))
        preview.onClick = { [weak self] in
            guard let self else { return }
            self.window?.makeFirstResponder(nil)
            self.previewBlocked = self.onPreview?() != true
            self.needsDisplay = true
        }
        addSubview(preview)
        update(.init(), theme:.cozyRoom)
    }

    required init?(coder:NSCoder) { nil }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }
    override func mouseDown(with event:NSEvent) { window?.makeFirstResponder(nil) }

    private func submit(_ index: Int) {
        let value = fields[index].stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        if index == 0 {
            if let minutes = Int(value), (1...1440).contains(minutes) { prefs.minutes = minutes }
        } else {
            let parts = value.replacingOccurrences(of:"：",with:":").components(separatedBy:":")
            if parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]),
               (0...23).contains(h), (0...59).contains(m) {
                let minute = h * 60 + m
                if index == 1 && minute != prefs.sleepEnd { prefs.sleepStart = minute }
                if index == 2 && minute != prefs.sleepStart { prefs.sleepEnd = minute }
            }
        }
        commit()
    }

    private func commit() {
        changed?(prefs)
        update(prefs,theme:theme)
    }

    private func restoreFields() {
        let values = [String(prefs.minutes)] + [prefs.sleepStart,prefs.sleepEnd].map {
            String(format:"%02d:%02d", $0/60, $0%60)
        }
        for (field, value) in zip(fields,values) where field.currentEditor() == nil { field.stringValue = value }
    }

    func update(_ prefs: IdlePreferences, theme: AppTheme) {
        self.prefs = prefs
        self.theme = theme
        let p = theme.palette
        preview.style(theme, primary:true, size:11)
        for (i, toggle) in switches.enumerated() {
            toggle.isOn = prefs[keyPath:keys[i]]
            toggle.trackBorder = p.isDark ? nil : p.border
            toggle.onColor = p.focusAccent
            toggle.offColor = p.isDark ? p.dialTrack : PaperAppearance.alternateFloor
            toggle.knobOffColor = p.primaryText
        }
        for (i, button) in buttons.enumerated() {
            button.style(theme, primary:i < 5 && prefs.minutes == presets[i], size:i < 5 ? 11 : 15)
        }
        for (i, field) in fields.enumerated() {
            field.isEnabled = i == 0 || prefs.sleepProtection || prefs.automaticSleep
            field.textColor = field.isEnabled ? p.primaryText : p.mutedText
        }
        restoreFields()
        needsDisplay = true
    }

    private var mid: CGFloat { bounds.midX.rounded() }
    private var top: CGFloat { max(8, (bounds.height-164)/2) }

    override func layout() {
        super.layout()
        let w = mid - 28
        switches[0].frame = CGRect(x:mid-43,y:top,width:28,height:18)
        switches[1].frame = CGRect(x:bounds.width-43,y:top,width:28,height:18)
        switches[4].frame = switches[1].frame.offsetBy(dx:0,dy:64)
        switches[3].frame = switches[1].frame.offsetBy(dx:0,dy:21)
        switches[2].frame = switches[1].frame.offsetBy(dx:0,dy:42)
        preview.frame = CGRect(x:bounds.width-83,y:top+134,width:68,height:28)
        let step = (w+4)/5
        for i in 0..<5 {
            buttons[i].frame = CGRect(x:14+CGFloat(i)*step,y:top+87,width:step-4,height:23)
        }
        buttons[5].frame = CGRect(x:14,y:top+51,width:28,height:26)
        buttons[6].frame = CGRect(x:mid-42,y:top+51,width:28,height:26)
        fields[0].frame = CGRect(x:49,y:top+55,width:mid-98,height:18)
        let half = (w-20)/2
        fields[1].frame = CGRect(x:mid+17,y:top+92,width:half-6,height:18)
        fields[2].frame = fields[1].frame.offsetBy(dx:half+20,dy:0)
    }

    override func draw(_ dirtyRect:NSRect) {
        let p = theme.palette
        if p.isDark { p.canvasBG.setFill(); bounds.fill() } else { PaperAppearance.draw(in:bounds) }
        p.border.setFill()
        CGRect(x:mid-1,y:top-1,width:1.5,height:114).fill()
        CGRect(x:14,y:top+123,width:bounds.width-28,height:1.5).fill()
        for field in fields {
            let box = field.frame.insetBy(dx:-3,dy:-4)
            p.inputBG.setFill()
            box.fill()
            let border = NSBezierPath(rect:box)
            border.lineWidth = 1.5
            p.border.setStroke()
            border.stroke()
        }
        func label(_ text:String, _ x:CGFloat, _ y:CGFloat, _ size:CGFloat = 12, _ subtle:Bool = false) {
            drawPanelLabel(text, in:CGRect(x:x,y:top+y,width:x == 14 && y > 125 ? bounds.width-104 : (x == mid+14 && y < 80 ? mid-62 : mid-25),height:19),
                           color:subtle ? p.secondaryText : p.primaryText, size:size, weight:subtle ? .medium : .bold)
        }
        label(tr("久置提醒", "Idle alert"),14,0,14)
        label(tr("鼠标静止多久后提醒（分钟）", "Idle timeout (min)"),14,29,10.5,true)
        label(tr("键盘输入重置计时", "Typing resets timer"),mid+14,1)
        label(tr("敲玻璃静音", "Mute knocks"),mid+14,22)
        label(tr("久置免打扰", "Quiet hours"),mid+14,43)
        label(tr("奶蛙自动作息", "Auto bedtime"),mid+14,65)
        label("–",1.5*mid-4,93)
        label(away ? tr("奶蛙自由活动中，回座后重新计时", "Roaming · Timers restart on return") : previewBlocked ? tr("奶蛙正在忙，稍后再试播吧。", "Naifrog is busy. Try again shortly.") : tr("自动作息与久置免打扰共用右侧时段。", "Bedtime and quiet hours share this schedule."),14,132,10.5,!previewBlocked && !away)
        label(tr("点床可提前叫醒。久置演出按 Esc 退出。", "Click the bed to wake Naifrog. Press Esc to dismiss idle alerts."),14,149,10.5,true)
    }
}

#if WINDOWS_ART
extension IdleSettingsView {
    var exportControls: [String:NSView] {
        var controls: [String:NSView] = ["preview":preview, "minus":buttons[5], "plus":buttons[6]]
        for (name,v) in zip(["idle","typing","quiet","mute","sleep"], switches) { controls[name] = v }
        for (name,v) in zip(["minutes","bed","wake"], fields) { controls[name] = v }
        for (m,b) in zip(presets,buttons) { controls[String(m)] = b }
        return controls
    }
}
#endif
