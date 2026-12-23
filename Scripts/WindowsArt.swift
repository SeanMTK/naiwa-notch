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
                                   camera:CGSize(width:190,height:32),roomSize:.regular,hasPhysicalNotch:false)
        try WindowsControls(root:root).export(art:art,metrics:metrics)
        if CommandLine.arguments.contains("--controls") { return }
        let room = RoomCanvas(metrics:metrics, artwork:art)
        let gap = room.roomLayout.gapUnits
        let w = 1120, h = 408
        let stage = BreakoutStage(metrics: metrics, room: room.roomLayout)
        let show = BreakoutShow()
        if AppLanguage.current != .english {
            // Movable poses are independent of the wallpaper, language and destination.
            let painter = FrogPainter(sprite:art.seatedFrog,dumbbell:art.dumbbell)
            func sprite(_ name:String, _ pose:WanderPose) throws {
                let rep = NSBitmapImageRep(cgImage:painter.roamingSprite(pose))
                try rep.representation(using:.png,properties:[:])!.write(to:root.appendingPathComponent("roam"+name+".png"))
            }
            try RainAmbienceController.synthesizeRainWAV().write(to:root.appendingPathComponent("rain.wav"))
            for (name,action,gesture) in [("stretch",RoamAction.stretch,WanderPose.Gesture.fullStretch),
                                          ("yawn",.yawn,.yawn),("peek",.peek,.peek)] {
                let pose = RoamMotion(action,from:786+gap+384,gap:gap)
                for i in 0..<Int(round((pose.duration-pose.arrival)*20)) {
                    try sprite(name+String(i),WanderPose(gesture,Double(i)/20))
                }
            }
            for i in 0..<92 { try sprite("idle\(i)",WanderPose(.idle,Double(i)/20)) }
            for i in 0..<63 { try sprite("window\(i)",WanderPose(.window,4.79+Double(i)/20)) }
            for i in 0..<64 { try sprite("rest\(i)",WanderPose(.rest,Double(i)/20)) }
            for i in 0...12 {
                var pose = WanderPose(.rest,0)
                pose.facing = -easeSeat(0,12,Double(i))
                try sprite("turn\(i)",pose)
            }
            for i in 0..<32 {
                var pose = WanderPose(.rest,Double(i)/20)
                pose.facing = -1
                pose.stroll(Double(i),from:0,to:-129,steps:4,duration:32)
                try sprite("step\(i)",pose)
            }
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
                                      bitmapInfo:CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)!
                    c.translateBy(x:0,y:472)
                    c.scaleBy(x:2,y:-2)
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = NSGraphicsContext(cgContext:c,flipped:true)
                    room.draw(room.bounds)
                    NSGraphicsContext.restoreGraphicsState()
                    let pixels = c.data!.bindMemory(to:UInt32.self, capacity:w*h)
                    if base.isEmpty {
                        base = Array(UnsafeBufferPointer(start:pixels,count:w*h))
                        let png = NSBitmapImageRep(cgImage:c.makeImage()!).representation(using:.png, properties:[:])!
                        try png.write(to:root.appendingPathComponent(prefix + name + ".png"))
                        return
                    }
                    // Leave the repeated pixels intact for solid compression across
                    // frames. Each span is (offset, count, Pbgra32 pixels), in UInt32s.
                    var spans: [UInt32] = [UInt32(w),UInt32(h)]
                    var i = 0
                    while i < base.count {
                        if pixels[i] == base[i] { i += 1; continue }
                        let start = i
                        while i < base.count && pixels[i] != base[i] { i += 1 }
                        spans.append(UInt32(start))
                        spans.append(UInt32(i-start))
                        spans.append(contentsOf:UnsafeBufferPointer(start:pixels+start,count:i-start))
                    }
                    let data = spans.withUnsafeBytes { Data($0) }
                    try data.write(to:root.appendingPathComponent(prefix + name + ".frame"))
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
                    for (suffix,light) in [("d",WindowScene.Light.day),("n",.night),("a",.dawn),("e",.dusk)] {
                        room.windowPainter.setScene(.init(light:light, sky:sky))
                        base = []
                        let key = "sky\(j)" + suffix
                        try render(key)
                        for i in 1..<24 {
                            room.windowPainter.exportTime(Double(i)/(j >= 2 ? 8 : 2))
                            try render(key+"-"+String(i))
                        }
                        room.windowPainter.exportTime(0)
                    }
                }
                room.windowPainter.setScene(.init(light: dark ? .night : .day, sky:.clear))
                base = []
                try render("")
            }
            let locale = AppLanguage.current == .english ? "en" : "zh"
            for (name,kind) in [("water",ReminderKind.water),("move",.exercise)] {
                room.reminderConfirmation = .init(kind:kind,elapsed:1,dismissElapsed:nil)
                try render(locale+"ok"+name)
            }
            room.reminderConfirmation = nil
            if AppLanguage.current != .english {
                room.musicState = false
                try render("paused")
                room.musicState = true
                for i in 0..<56 {
                    room.exportBeat(Double(i)*60/104/14)
                    try render("beat"+String(i))
                }
                room.musicState = nil
            }
            // Chair transitions and prop handling depend on the furniture artwork.
            for (action,name) in [(RoamAction.leaving,"leave"),(.returning,"return"),(.water,"sip"),(.exercise,"lift")] {
                let motion = RoamMotion(action,from:786+gap+384,gap:gap)
                let count = Int(ceil((motion.duration-motion.arrival)*20 - 1e-7))
                for i in 0..<count {
                    let frame = motion.frame(at:motion.arrival+Double(i)/20)
                    let en = AppLanguage.current == .english
                    if en {
                        guard case let .exercise(fly) = frame, fly.bubbleState.alpha > 0.01 else { continue }
                    }
                    room.displayRoam(frame,interactive:false,question:nil)
                    try render((en ? "en" : "") + name + String(i))
                }
            }
            room.displayRoam(nil,interactive:true,question:nil)
            room.agendaGlance = 1
            try render("look")
            room.agendaGlance = 0
            if AppLanguage.current != .english {
                let bed = BedtimeSleep(stage:.goToBed,time:0,gapUnits:gap)
                for i in 0..<Int(ceil((bed.goToBedDuration-bed.tA_WalkEnd)*20)) {
                    room.bedtimeSleep = .init(stage:.goToBed,time:bed.tA_WalkEnd + Double(i)/20,gapUnits:gap)
                    try render("tuck" + String(i))
                }
            }
            room.bedtimeSleep = nil
            let bed = BedtimeSleep(stage:.goToBed,time:0,gapUnits:gap)
            let times = ["water":WaterBreak.duration,"move":DumbbellFly(at:0,gapUnits:gap).duration,
                         "jump":FocusCelebrationState.duration,"bed":bed.goToBedDuration,
                         "wake":bed.wakeUpDuration,"disturbed":BedtimeSleep(stage:.wakeUpToChair,time:0,disturbedWake:true,gapUnits:gap).wakeUpDuration,
                         "sleep":10.4]
            try JSONEncoder().encode(times).write(to:root.appendingPathComponent("times.json"))
            for (key,seconds) in times {
                let en = AppLanguage.current == .english
                if en && key != "move" { continue }
                let rate = key == "sleep" ? 10.0 : 24.0
                for i in 0..<Int(ceil(seconds*rate)) {
                    let t = Double(i)/rate
                    switch key {
                    case "bed": room.bedtimeSleep = .init(stage:.goToBed,time:t,gapUnits:gap)
                    case "wake","disturbed":
                        room.bedtimeSleep = .init(stage:.wakeUpToChair,time:t,disturbedWake:key == "disturbed",gapUnits:gap)
                    case "sleep": room.bedtimeSleep = .init(stage:.sleepLoop,time:t,sleepClock:t,gapUnits:gap)
                    case "water": room.waterBreak = WaterBreak(at:t)
                    case "move":
                        let pose = DumbbellFly(at:t,gapUnits:gap)
                        if en && pose.bubbleState.alpha <= 0.01 { continue }
                        room.dumbbellFly = pose
                    default: room.focusCelebration = .init(time:t,label:"")
                    }
                    try render((en ? "en" : "") + key + String(i))
                }
                room.bedtimeSleep = nil
                room.waterBreak = nil
                room.dumbbellFly = nil
                room.focusCelebration = nil
            }
        }
    }
}
