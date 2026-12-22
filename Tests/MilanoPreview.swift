import AppKit
import ImageIO

// Verify the live renderer without launching the application or requesting permissions.
@main struct MilanoPreview {
    @MainActor static func main() throws {
        let art = try RoomArtwork(studyRoom: URL(fileURLWithPath:"Art/Scenes/奶蛙小房间-双状态概念稿.png"),
                                  frog: URL(fileURLWithPath:"Art/Characters/naifrog/references/奶蛙-低像素角色小样.png"))
        for size in RoomSize.allCases {
            let metrics = NotchMetrics(screenFrame:CGRect(x:0,y:0,width:1440,height:900),centerX:720,
                                       camera:CGSize(width:190,height:size == .compact ? 37 : 32),roomSize:size)
            let room = RoomCanvas(metrics:metrics,artwork:art)
            let w = Int(size.canvas.width*2), h = Int((size.canvas.height-metrics.camera.height)*2)
            let gap = room.roomLayout.gapUnits
            func render(_ name:String, _ scene:WindowScene) throws -> CGImage {
                room.windowPainter.setScene(scene)
                room.layout()
                let c = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,
                                  space:CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
                c.translateBy(x:0,y:size.canvas.height*2)
                c.scaleBy(x:2,y:-2)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext:c,flipped:true)
                room.draw(room.bounds)
                NSGraphicsContext.restoreGraphicsState()
                let image = c.makeImage()!
                if !name.isEmpty {
                    let data = NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])!
                    try data.write(to:URL(fileURLWithPath:"build/\(name).png"))
                }
                return image
            }
            let night = WindowScene(light:.night,sky:.clear)
            let day = WindowScene(light:.day,sky:.clear)
            let dawn = WindowScene(light:.dawn,sky:.clear)
            let original = try render("",day)
            let buttons = room.subviews.compactMap { $0 as? ClearActionButton }
            let windowButton = buttons.first { $0.accessibilityLabel() == "窗外天气" }!
            let furniture = buttons.filter { $0 !== windowButton }.map(\.frame)
            room.theme = .darkNotch
            let study = try render("milano-\(size)",night)
            let window = MilanoRoom.window(room.roomLayout,metrics.camera.height)
            precondition(windowButton.frame == window)
            precondition(furniture == buttons.filter { $0 !== windowButton }.map(\.frame))
            precondition(room.bounds.contains(window) && window.maxY <= room.roomLayout.bed.minY + 8)
            precondition(!CFEqual(study.dataProvider!.data!, original.dataProvider!.data!))
            if size == .regular {
                _ = try render("milano-day",day)
                _ = try render("milano-snow",.init(light:.night,sky:.snow))
                _ = try render("milano-dusk",.init(light:.dusk,sky:.clear))
                room.bedtimeSleep = BedtimeSleep(stage:.sleepLoop,time:2,sleepClock:2,gapUnits:gap)
                _ = try render("milano-sleep",night)
                room.bedtimeSleep = nil
                room.waterBreak = WaterBreak(at:4.46)
                _ = try render("milano-water",.init(light:.day,sky:.rain))
                room.waterBreak = nil
                let t = DumbbellFly(at:0,gapUnits:gap).tRep1LiftEnd
                room.dumbbellFly = DumbbellFly(at:t,gapUnits:gap)
                _ = try render("milano-fly",dawn)
                room.dumbbellFly = nil
                room.focusCelebration = .init(time:1.265,label:"专注 30 分钟完成 ✦")
                _ = try render("milano-jump",night)
                room.focusCelebration = nil
            }
            room.theme = .cozyRoom
            let restored = try render("",day)
            precondition(CFEqual(original.dataProvider!.data!, restored.dataProvider!.data!))
        }
        let settings = SettingsView(frame:CGRect(x:0,y:0,width:536,height:204))
        settings.configureRoomPreviews(art)
        settings.update(theme:.darkNotch,allowOvertimeFlow:false,pinned:false,opensOnHover:true,roomSize:.regular)
        let bitmap = CGContext(data:nil,width:1072,height:408,bitsPerComponent:8,bytesPerRow:0,
                               space:CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        bitmap.translateBy(x:0,y:408)
        bitmap.scaleBy(x:2,y:-2)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext:bitmap,flipped:true)
        func renderView(_ view:NSView) {
            guard !view.isHidden else { return }
            bitmap.saveGState()
            bitmap.translateBy(x:view.frame.minX,y:view.frame.minY)
            view.layout()
            view.draw(view.bounds)
            for child in view.subviews { renderView(child) }
            bitmap.restoreGState()
        }
        renderView(settings)
        NSGraphicsContext.restoreGraphicsState()
        let data = NSBitmapImageRep(cgImage:bitmap.makeImage()!).representation(using:.png,properties:[:])!
        try data.write(to:URL(fileURLWithPath:"build/milano-settings.png"))
        print("PASS Milano sizes, weather, furniture, activity poses and light theme round trip")
    }
}
