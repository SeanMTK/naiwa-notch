import AppKit

// Render with the same geometry and poses as the Mac. Each transparent frame
// contains only pixels that differ from the static room, so seeking is cheap.
@main struct WindowsArt {
    @MainActor static func main() throws {
        let art = try RoomArtwork(studyRoom: URL(fileURLWithPath:"Art/Scenes/奶蛙小房间-双状态概念稿.png"),
                                  frog: URL(fileURLWithPath:"Art/Characters/naifrog/references/奶蛙-低像素角色小样.png"))
        let root = URL(fileURLWithPath: "build/Scenes")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let head = NSBitmapImageRep(data: art.head.tiffRepresentation!)!
        try head.representation(using:.png, properties:[:])!.write(to: root.appendingPathComponent("head.png"))
        let metrics = NotchMetrics(screenFrame: CGRect(x:0,y:0,width:1440,height:900), centerX:720,
                                   camera:CGSize(width:190,height:32),roomSize:.regular)
        let room = RoomCanvas(metrics:metrics, artwork:art)
        let gap = room.roomLayout.gapUnits
        let w = 560, h = 204
        let stage = BreakoutStage(metrics: metrics, room: room.roomLayout)
        let show = BreakoutShow()
        if AppLanguage.current != .english {
            for i in 0...1 {
                try KnockSound.wav(i).write(to: root.appendingPathComponent("tap\(i).wav"))
            }
            for i in 0..<180 {
                let pose = show.frame(at: Double(i)/20, stage: stage)
                let c = CGContext(data:nil,width:336,height:240,bitsPerComponent:8,bytesPerRow:0,
                                  space:CGColorSpace(name:CGColorSpace.sRGB)!,
                                  bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
                c.translateBy(x:168,y:120)
                let scale = 200 / pose.box.height
                c.scaleBy(x:scale,y:-scale)
                c.translateBy(x:-pose.box.midX,y:-pose.box.midY)
                BreakoutDrawing(pose).draw(in:c, bounds:.zero, showBubble:false)
                let png = NSBitmapImageRep(cgImage:c.makeImage()!).representation(using:.png, properties:[:])!
                try png.write(to:root.appendingPathComponent("knock\(i).png"))
            }
        }
        for dark in [false,true] {
            let prefix = dark ? "dark" : "light"
            room.theme = dark ? .darkNotch : .cozyRoom
            room.windowPainter.setScene(.init(light: dark ? .night : .day, sky:.clear))
            room.layout()
            var base: [UInt32] = []
            func render(_ name: String) throws {
                try autoreleasepool {
                    let c = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                                      space:CGColorSpace(name:CGColorSpace.sRGB)!,
                                      bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
                    c.translateBy(x:0,y:236)
                    c.scaleBy(x:1,y:-1)
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = NSGraphicsContext(cgContext:c,flipped:true)
                    room.draw(room.bounds)
                    NSGraphicsContext.restoreGraphicsState()
                    let pixels = c.data!.bindMemory(to:UInt32.self, capacity:w*h)
                    if base.isEmpty { base = Array(UnsafeBufferPointer(start:pixels,count:w*h)) }
                    else { for i in base.indices where pixels[i] == base[i] { pixels[i] = 0 } }
                    let png = NSBitmapImageRep(cgImage:c.makeImage()!).representation(using:.png, properties:[:])!
                    try png.write(to:root.appendingPathComponent(prefix + name + ".png"))
                }
            }
            try render("")
            if AppLanguage.current != .english {
                room.onStage = true
                for i in 0..<25 {
                    room.updateBreakout(show.frame(at:Double(i)/20,stage:stage))
                    try render("exit\(i)")
                }
                room.updateBreakout(nil)
                room.onStage = false
                let skies: [WindowScene.Sky] = [.clear,.cloud,.rain,.snow,.storm]
                for (j, sky) in skies.enumerated() {
                    for night in [false,true] {
                        room.windowPainter.setScene(.init(light:night ? .night : .day, sky:sky))
                        base = []
                        try render("sky\(j)" + (night ? "n" : "d"))
                    }
                }
                room.windowPainter.setScene(.init(light: dark ? .night : .day, sky:.clear))
                base = []
                try render("")
            }
            room.agendaGlance = 1
            try render("look")
            room.agendaGlance = 0
            room.bedtimeSleep = .init(stage:.sleepLoop,time:2,sleepClock:2,gapUnits:gap)
            try render("sleep")
            room.bedtimeSleep = nil
            for i in 0..<120 {
                room.waterBreak = WaterBreak(at:Double(i)/12)
                try render("water\(i)")
            }
            room.waterBreak = nil
            let duration = DumbbellFly(at:0,gapUnits:gap).duration
            for i in 0..<168 {
                let pose = DumbbellFly(at:Double(i)*duration/168,gapUnits:gap)
                room.dumbbellFly = pose
                let en = AppLanguage.current == .english
                if !en || pose.bubbleState.alpha > 0.01 { try render((en ? "en" : "") + "move\(i)") }
            }
            room.dumbbellFly = nil
            for i in 0..<63 {
                room.focusCelebration = .init(time: Double(i)/12,label:"✦")
                try render("jump\(i)")
            }
            room.focusCelebration = nil
        }
    }
}
