import AppKit

@main struct CompanionViewTests {
    @MainActor static func main() throws {
        let artwork = try RoomArtwork(
            studyRoom: URL(fileURLWithPath:"Art/Scenes/奶蛙小房间-双状态概念稿.png"),
            frog: URL(fileURLWithPath:"Art/Characters/naifrog/references/奶蛙-低像素角色小样.png"))
        let settings = IdleSettingsView(frame:.zero)
        let toggles = settings.subviews.compactMap { $0 as? CompactToggleSwitch }
        let fields = settings.subviews.compactMap { $0 as? NotchTextField }
        var prefs = IdlePreferences()
        settings.changed = { prefs = $0 }
        toggles[2].onToggle?(false)
        precondition(!fields[1].isEnabled && !prefs.sleepProtection)
        toggles[4].onToggle?(true)
        precondition(fields[1].isEnabled && prefs.automaticSleep && !prefs.enabled)
        fields[1].stringValue = "23：15"
        fields[1].onEditingChanged?(false)
        precondition(prefs.sleepStart == 1395)
        fields[2].stringValue = "23:15"
        fields[2].onEditingChanged?(false)
        precondition(prefs.sleepEnd == 480)
        for size in RoomSize.allCases {
            let metrics = NotchMetrics(screenFrame:CGRect(x:0,y:0,width:1440,height:900),
                                       centerX:720,camera:CGSize(width:190,height:37),roomSize:size)
            let room = RoomCanvas(metrics:metrics,artwork:artwork)
            room.isInteractive = true
            room.layout()
            let buttons = room.subviews.compactMap { $0 as? ClearActionButton }
            let bed = buttons.first { $0.accessibilityLabel()?.contains("小床") == true }!
            let water = buttons.first { $0.accessibilityLabel() == "饮水机，喝水" }!
            precondition(bed.isEnabled && water.isEnabled)
            room.focusCelebration = .init(time:1.2,label:"专注 30 分钟完成 · 点这里查看关联待办")
            room.layout()
            precondition(!bed.isEnabled && !water.isEnabled)
            let badge = buttons.first { !$0.isHidden && $0.isEnabled && $0.toolTip == "打开专注时长" }!
            precondition(room.bounds.contains(badge.frame))
            var opened = false
            room.onDesk = { opened = true }
            _ = badge.target?.perform(badge.action!, with:badge)
            precondition(opened)
            room.focusCelebration = nil
            precondition(bed.isEnabled && water.isEnabled)
            room.isInteractive = false
            precondition(!room.windowPainter.isAnimating)
            for theme in AppTheme.allCases {
                settings.frame = CGRect(x:0,y:0,width:size.canvas.width - 24 - (size == .compact ? 102 : 112),
                                        height:size.canvas.height - 37)
                settings.update(prefs,theme:theme)
                settings.layout()
                for (index,view) in settings.subviews.enumerated() {
                    precondition(settings.bounds.contains(view.frame))
                    for other in settings.subviews.dropFirst(index+1) { precondition(!view.frame.intersects(other.frame)) }
                }
            }
        }
        let runner = FrogStrikeOverlayView(frame:CGRect(x:0,y:0,width:250,height:32))
        precondition(runner.hitTest(CGPoint(x:120,y:16)) == nil)
        let bitmap = CGContext(data:nil,width:1000,height:128,bitsPerComponent:8,bytesPerRow:0,
                               space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        bitmap.translateBy(x:0,y:128)
        bitmap.scaleBy(x:4,y:-4)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext:bitmap,flipped:true)
        NSColor.hex(0x292824).setFill()
        runner.bounds.fill()
        let title = "整理数据，写完今天的实验记录"
        drawPanelLabel(title,in:CGRect(x:29,y:9,width:207,height:17),color:.white,size:11.2)
        let frame = FrogStrikeFrame(itemID:UUID(),lineStart:CGPoint(x:29,y:16),lineEnd:CGPoint(x:175,y:16),progress:0.65)
        runner.activeFrames = [frame]
        runner.accentColor.setFill()
        CGRect(x:29,y:15.2,width:frame.currentTip.x-29,height:1.6).fill()
        runner.draw(runner.bounds)
        NSGraphicsContext.restoreGraphicsState()
        let data = NSBitmapImageRep(cgImage:bitmap.makeImage()!).representation(using:.png,properties:[:])!
        try data.write(to:URL(fileURLWithPath:"build/runner.png"))
        print("PASS companion preferences, layout, celebration exclusivity and desk hot spot across all room sizes")
    }
}
