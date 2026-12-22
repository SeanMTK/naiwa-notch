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
