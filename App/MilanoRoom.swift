import AppKit

/// The room uses the same top-down furniture coordinates as the motion rigs.
/// Only the wall and furniture are cached. Glass, weather, weights and the frog
/// remain independent so a running action can change theme without restarting.
final class MilanoRoom {
    private var background: CGImage?
    private var size = CGSize.zero
    private var header: CGFloat = 0

    static func window(_ room: StudyRoomLayout, _ camera: CGFloat) -> CGRect {
        let top = camera + 31 * room.scale
        return CGRect(x: room.left.minX + 65 * room.scale, y: top, width: 379 * room.scale,
                      height: max(1, room.scene.minY + 100 * room.scale - top))
    }

    @MainActor func draw(in cg: CGContext, bounds: CGRect, room: StudyRoomLayout, camera: CGFloat,
              weather: WindowPainter, emptyRack: Bool, frog: CGImage, seated: CGFloat) {
        guard room.scale > 0 else { return }
        let pane = Self.window(room, camera)
        if size != bounds.size || camera != header || background == nil {
            let density: CGFloat = 3
            guard let bitmap = CGContext(data:nil, width:Int(ceil(bounds.width*density)),
                height:Int(ceil(bounds.height*density)), bitsPerComponent:8, bytesPerRow:0,
                space:CGColorSpace(name:CGColorSpace.sRGB)!, bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return }
            bitmap.translateBy(x:0, y:CGFloat(bitmap.height))
            bitmap.scaleBy(x:density, y:-density)
            bitmap.setFillColor(NSColor.hex(0x161513).cgColor)
            bitmap.fill(bounds)
            bitmap.clip(to: CGRect(x:0,y:camera,width:bounds.width,height:bounds.height-camera))
            bitmap.translateBy(x:room.left.minX,y:room.left.minY)
            bitmap.scaleBy(x:room.scale,y:room.scale)
            let p = InteriorInk(c:bitmap)
            let top = (camera-room.scene.minY)/room.scale
            let right = (room.right.minX-room.left.minX)/room.scale
            p.shell(top:top, right:right, bottom:(bounds.height-room.scene.minY)/room.scale)
            p.bed()
            p.rack()
            bitmap.translateBy(x:right,y:0)
            p.dispenser()
            p.studio(top:top)
            size = bounds.size
            header = camera
            background = bitmap.makeImage()
        }
        if let background {
            cg.saveGState()
            cg.translateBy(x:0, y:CGFloat(background.height)/3)
            cg.scaleBy(x:1/3, y:-1/3)
            cg.draw(background, in:CGRect(x:0,y:0,width:background.width,height:background.height))
            cg.restoreGState()
        }
        weather.drawMilanoWindow(pane, in:cg)
        if !emptyRack {
            cg.saveGState()
            cg.translateBy(x:room.left.minX,y:room.left.minY)
            cg.scaleBy(x:room.scale,y:room.scale)
            for grip in [DumbbellFly.leftRackGrip,DumbbellFly.rightRackGrip] {
                cg.saveGState()
                cg.translateBy(x:grip.x,y:grip.y)
                Self.weight(in:cg)
                cg.restoreGState()
            }
            cg.restoreGState()
        }
        if seated > 0 {
            let rect = room.roomRect(WaterBreak.sprite)
            cg.saveGState()
            cg.setAlpha(seated)
            cg.translateBy(x:rect.minX,y:rect.maxY)
            cg.scaleBy(x:1,y:-1)
            cg.draw(frog, in:CGRect(origin:.zero,size:rect.size))
            cg.restoreGState()
        }
    }

    static func weight(in context: CGContext) {
        let p = InteriorInk(c:context)
        p.shade(-52,-6,104,12,[0x706355,0xf4dab5,0x68503b,0x372d27],3)
        for x:CGFloat in [-46,20] {
            p.shade(x,-24,26,48,[0x958779,0x4b4845,0x292929,0x151419],6)
            p.box(x+3,-21,2,42,0xb8aaa0,0.48)
            p.box(x+18,-23,3,46,0xd8a670,0.84)
            p.box(x+23,-19,2,39,0x090909,0.65)
        }
    }
}

private struct InteriorInk {
    let c: CGContext
    typealias F = CGFloat
    func color(_ v:Int, _ a:F = 1) -> CGColor {
        CGColor(srgbRed:F(v>>16)/255,green:F((v>>8)&255)/255,blue:F(v&255)/255,alpha:a)
    }
    func box(_ x:F,_ y:F,_ w:F,_ h:F,_ v:Int,_ a:F = 1,_ r:F = 0) {
        c.setFillColor(color(v,a))
        let rect = CGRect(x:x,y:y,width:w,height:h)
        if r == 0 { c.fill(rect) }
        else {
            c.addPath(CGPath(roundedRect:rect,cornerWidth:r,cornerHeight:r,transform:nil))
            c.fillPath()
        }
    }
    func oval(_ x:F,_ y:F,_ w:F,_ h:F,_ v:Int,_ a:F = 1) {
        c.setFillColor(color(v,a))
        c.fillEllipse(in:CGRect(x:x-w/2,y:y-h/2,width:w,height:h))
    }
    func stroke(_ points:[(F,F)], _ width:F,_ v:Int,_ alpha:F = 1) {
        c.setStrokeColor(color(v,alpha))
        c.setLineWidth(width)
        c.setLineJoin(.round)
        c.setLineCap(.round)
        c.addLines(between:points.map { CGPoint(x:$0.0,y:$0.1) })
        c.strokePath()
    }
    func shape(_ points:[(F,F)],_ v:Int,_ a:F = 1) {
        c.setFillColor(color(v,a))
        c.addLines(between:points.map { CGPoint(x:$0.0,y:$0.1) })
        c.closePath()
        c.fillPath()
    }
    func shade(_ x:F,_ y:F,_ w:F,_ h:F,_ tones:[Int],_ r:F = 0, across:Bool = false) {
        guard w > 0, h > 0 else { return }
        c.saveGState()
        let rect = CGRect(x:x,y:y,width:w,height:h)
        c.addPath(CGPath(roundedRect:rect,cornerWidth:r,cornerHeight:r,transform:nil))
        c.clip()
        let g = CGGradient(colorsSpace:nil,colors:tones.map { color($0) } as CFArray,locations:nil)!
        c.drawLinearGradient(g,start:rect.origin,end:CGPoint(x:across ? x+w : x,y:across ? y : y+h),options:[])
        c.restoreGState()
    }
    func glow(_ x:F,_ y:F,_ rx:F,_ ry:F,_ v:Int,_ a:F) {
        c.saveGState()
        c.translateBy(x:x,y:y)
        c.scaleBy(x:rx,y:ry)
        let colors = [color(v,a),color(v,a*0.34),color(v,0)]
        let g = CGGradient(colorsSpace:nil,colors:colors as CFArray,locations:nil)!
        c.drawRadialGradient(g,startCenter:.zero,startRadius:0,endCenter:.zero,endRadius:1,options:[])
        c.restoreGState()
    }

    func shell(top:F, right:F, bottom:F) {
        let width = right+730
        let h = 224-top
        shade(-100,top,width+200,h,[0x211f20,0x45403b,0x302d2c,0x211f1f])
        glow(790,top+120,570,385,0xd7b390,0.22)
        for x:F in [485,674,970] {
            box(x,top,2,h,0x110e0e,0.7)
            box(x+2,top,1,h,0xc79b6a,0.28)
        }
        // Walnut lining, with recessed bronze shadow gap and a washed ceiling.
        for (x,w) in [(-80.0,570.0),(right+184,640.0)] {
            shade(x,top,w,h,[0x1b1513,0x493025,0x2f201c,0x211918],across:true)
            for i in 0..<Int(w/13) {
                let u = x+F(i)*13
                box(u,top,4,h,0x120e0c,0.74)
                box(u+4,top,2,h,0xd29568,0.27)
                box(u+8,top,2,h,0xffca89,0.035*F(i%4))
            }
        }
        box(-100,top,width+200,10,0x171312)
        box(488,top+9,right-304,3,0xffdea2,0.94)
        glow(820,top+8,550,98,0xffbd70,0.45)
        // Tall dark metal reveal. The opening is filled by the live skyline.
        box(49,top+16,410,102-top,0x120f10)
        box(58,top+24,394,86-top,0x574439)
        box(60,top+26,390,81-top,0x181719)
        box(41,108,422,9,0x9d7951)
        box(42,113,422,9,0x211a18)
        // Honed stone slabs and muted reflections.
        box(-100,210,width+200,14,0x161516)
        shade(-100,224,width+200,bottom-224,[0x272322,0x4b423b,0x302e2c,0x252426])
        for y:F in [248,304,384] {
            box(-100,y,width+200,1.7,0x161414,0.7)
            box(-100,y+2,width+200,1,0xffd5a4,0.12)
        }
        for i in -1...6 {
            let x = F(i)*295+23
            stroke([(x,224),(x+(x-width/2)*0.22,400)],1.6,0x181715,0.6)
        }
        glow(255,292,228,170,0x7498c3,0.18)
        glow(531,252,190,130,0xe79240,0.21)
        glow(right+510,270,310,140,0xffb466,0.17)
        // Subtle pores on the limewash and mineral flecks in the floor are
        // deterministic so resizing or switching appearances cannot cause noise flicker.
        var seed: UInt32 = 5173
        func sample() -> F {
            seed = 1664525 &* seed &+ 1013904223
            return F(seed >> 8) / 16777216
        }
        for i in 0..<8000 {
            let floor = i % 2 == 0
            let x = floor ? width*sample() : 491+(right-310)*sample()
            let y = floor ? 226+(bottom-226)*sample() : top+h*sample()
            box(x,y,floor ? 5 : 2,1.4,i%3 == 0 ? 0x080600 : 0xffebc8,0.022+sample()*0.042)
        }
        // A single framed geometric print on limewash.
        let artX = (674 + right + 30)/2 - 81
        let artY = top+68
        glow(artX+87,artY+118,163,184,0x090808,0.5)
        box(artX+5,artY+7,164,207,0x191311,0.48)
        box(artX,artY,164,207,0x191817)
        box(artX+3,artY+3,158,201,0xa5815f)
        box(artX+6,artY+6,152,195,0xdcc9ac)
        box(artX+20,artY+20,124,167,0xc9b699)
        oval(artX+94,artY+60,63,63,0xa74f32)
        oval(artX+66,artY+116,92,92,0x353331)
        box(artX+20,artY+116,92,71,0x353331)
        oval(artX+88,artY+130,68,68,0xe6d5b8)
        box(artX+54,artY+130,68,57,0xe6d5b8)
        for i in 0..<5 { box(artX+76+F(i)*11,artY+128,2,59,0x826950) }
        // Opaline glass pendant with a spun brass cap.
        let lampY:F = top + h*0.44
        glow(559,lampY,180,210,0xffaf4c,0.46)
        stroke([(559,top),(559,lampY)],3,0x161312)
        shade(549,lampY-44,20,22,[0x674330,0xfed68f,0xa67040],3,across:true)
        oval(559,lampY,74,74,0xffda92)
        oval(559,lampY-3,71,67,0xfff4d7)
        glow(559,lampY,85,87,0xffe5a8,0.75)
    }

    func bed() {
        glow(262,267,270,33,0x080707,0.97)
        box(86,243,374,24,0x171211,1,5)
        glow(264,257,238,28,0xff9942,0.8)
        box(93,248,343,4,0xffda91)
        shade(42,100,55,150,[0xae9680,0x766153,0x3d3029],20,across:true)
        stroke([(54,235),(54,118),(60,108),(76,108)],2,0xe4c5a1,0.7)
        shade(67,168,410,65,[0xf6e5c9,0xcebaa1,0x98816f],22)
        shade(45,213,442,38,[0x79513b,0x492e23,0x32221d],10)
        box(60,219,410,2,0xd8a87b,0.48)
        // A pair of overstuffed linen pillows and a folded cashmere blanket.
        c.saveGState()
        c.translateBy(x:150,y:152)
        c.rotate(by:0.18)
        shade(-60,-28,115,52,[0xa58b71,0x685143],17)
        shade(-52,-20,120,50,[0xfff2da,0xe5d4b9,0xb29c81],17)
        stroke([(-47,16),(-31,21),(55,21)],2,0xffefd3,0.62)
        c.restoreGState()
        shade(205,151,275,75,[0xead8b9,0xcab59a,0x9a836f],19)
        stroke([(210,175),(279,172),(331,176),(392,173),(467,175)],2,0xffedcb,0.6)
        for i in 0...8 {
            let x = 229+F(i)*26
            let length = 12 + F((i*37)%29)
            shape([(x,222),(x+7,222-length),(x+10,222)],0x604432,0.11)
            shape([(x+10,222),(x+7,222-length),(x+15,222)],0xffefd2,0.16)
        }
        shade(333,157,92,81,[0xba6b45,0x8d432b,0x643224],6,across:true)
        for x:F in [342,349,407,414] { box(x,159,2,78,0xf5b481,0.55) }
        for i in 0..<14 { box(335+F(i)*6.6,237,3,6+F(i%3),0xc07752) }
        shade(195,148,54,78,[0xd3ba9b,0xf0e4ce,0xe2d0b4,0xac957d],12,across:true)
        stroke([(204,157),(203,208),(205,219)],1.7,0xfff6de,0.7)
        for i in 0..<9 { box(336,164+F(i)*8,88,1,0x542815,0.25) }
    }

    func rack() {
        glow(646,264,163,20,0x090606,0.88)
        for x:F in [537,733] {
            shade(x,190,18,72,[0x7a695a,0x2e2d2e,0x131314],3,across:true)
            box(x-7,259,32,6,0x121111,1,2)
        }
        box(546,225,197,8,0x181614)
        shade(522,181,247,21,[0x8b7567,0x393435,0x171515],5)
        box(528,186,235,3,0xc29261)
    }

    func dispenser() {
        glow(90,254,100,20,0x080606,0.88)
        box(44,240,94,16,0x161517,1,3)
        // Smoked blue reservoir on a brushed metal plinth.
        shade(45,30,92,84,[0x354048,0x92adb1,0x5b7a85,0x334954],16,across:true)
        box(49,54,83,4,0xa7e3ea,0.65)
        box(55,42,6,46,0xd5f7ff,0.56,3)
        shade(45,27,92,10,[0xa59076,0x514537],5)
        shade(31,97,120,152,[0x5c5957,0xc7c0b1,0x9e968b,0x494849],10,across:true)
        box(37,103,108,33,0x1b1f23,1,5)
        for x:F in [66,90,114] { oval(x,119,7,7,x == 90 ? 0x95ecff : 0x686f72) }
        box(51,141,80,94,0x393737,1,5)
        shade(56,147,70,83,[0x151516,0x2b383d,0x151616],3)
        box(75,148,32,15,0xbeb19e,1,3)
        box(82,161,18,12,0x85827a)
        box(61,228,60,4,0xb2e4f0)
        glow(91,212,38,48,0x86e1ff,0.24)
    }

    func studio(top:F) {
        // A recessed shelf in the ribbed smoked-walnut wall.
        let y:F = -50
        shade(226,top+32,458,y-top-32,[0x150f0d,0x382619,0x62422a,0x291c16])
        box(226,top+32,458,5,0x0c0b0a)
        box(226,y-8,458,12,0x231813)
        box(232,y+4,446,4,0xffdda4)
        glow(455,y+6,360,101,0xffa756,0.61)
        glow(472,y+44,314,207,0xf79b57,0.21)
        for (i,tone) in [0x948271,0xbf8c5a,0x272522,0xd1bda4,0xa95e3a].enumerated() {
            let x = 251+F(i)*19
            let h = [68.0,87,80,73,62][i]
            box(x,y-8-h,17,h,tone)
            box(x+2,y-23,13,3,0xffe3b8,0.6)
        }
        box(362,y-21,80,13,0xc6ad89)
        box(368,y-35,71,14,0x2a2b2b)
        box(372,y-31,37,2,0xb39d7c)
        // Travertine loop sculpture with a hollow centre.
        let loop = CGMutablePath()
        loop.addEllipse(in:CGRect(x:459,y:y-84,width:68,height:74))
        loop.addEllipse(in:CGRect(x:475,y:y-69,width:34,height:43))
        c.setFillColor(color(0xd5bd99))
        c.addPath(loop)
        c.fillPath(using:.evenOdd)
        box(466,y-16,54,8,0x9d8462)
        for (dx,dy) in [(-46.0,-95.0),(11,-124),(48,-101)] {
            stroke([(607,y-28),(607+dx*0.5,y+dy*0.8),(607+dx,y+dy)],3,0x908057)
            for i in 0...3 {
                let t = 0.49+F(i)*0.16
                let lx = 607+dx*t+(i%2 == 0 ? -6 : 6)
                let ly = y-22+(dy+20)*t
                c.saveGState()
                c.translateBy(x:lx,y:ly)
                c.rotate(by:i%2 == 0 ? -0.94 : 0.76)
                oval(0,0,13,31,i%2 == 0 ? 0x647359 : 0x99a178)
                c.restoreGState()
            }
        }
        shade(581,y-61,51,53,[0x7e6c58,0x493c32,0x2f2824],16,across:true)
        box(595,y-70,24,15,0x625143)
        // Cognac leather chair and blackened steel base.
        glow(343,273,130,19,0x080606,0.95)
        for x:F in [272,339,407] {
            stroke([(340,236),(x,260)],10,0x141417)
            stroke([(340,232),(x,257)],3,0x938071)
            oval(x,266,20,20,0x121215)
            oval(x,266,9,9,0x625950)
        }
        shade(327,204,24,45,[0x1e1c1d,0x827469,0x191819],3,across:true)
        stroke([(239,81),(267,201),(331,210)],13,0x141314)
        c.saveGState()
        c.translateBy(x:254,y:110)
        c.rotate(by:-0.17)
        shade(-24,-91,57,184,[0x583422,0xb56b3d,0x87452a,0x582e21],22,across:true)
        stroke([(-9,-77),(-8,69)],2,0xe1a16c,0.75)
        c.restoreGState()
        shade(257,182,191,36,[0xd79158,0x8f4a29,0x532b20],17)
        box(275,210,159,8,0x211c1b,1,4)
        // Black marble writing surface, a thin brass edge and a fluted pedestal.
        glow(575,269,177,20,0x070606,0.86)
        shade(620,175,77,92,[0x624330,0x38241d,0x261b17],5,across:true)
        for i in 0...7 { box(626+F(i)*9,177,3,85,0x190f0d,0.78) }
        box(627,264,62,4,0xb48a60)
        shade(468,168,12,97,[0xb89770,0x392f26,0x1c1918],2,across:true)
        shade(452,155,264,24,[0x73685e,0x373231,0x1b1a1c],3)
        stroke([(467,176),(488,164),(505,166),(529,155)],2,0xc9baa3,0.65)
        stroke([(628,156),(665,168),(668,164),(707,176)],1.8,0xd2bfa6,0.7)
        box(456,177,255,3,0xce9862)
        box(476,145,96,10,0x191a1c,1,3)
        for i in 0...8 { box(480+F(i)*10,144,8,4,0xc5b596) }
        box(632,79,11,71,0x212226)
        box(594,146,92,9,0x141417,1,3)
        box(597,146,86,2,0x918778)
        glow(592,78,129,123,0x94bddc,0.37)
        box(574,22,92,111,0x16161a,1,7)
        box(662,28,4,97,0xc0b7a5)
        shade(580,28,75,98,[0x597895,0xe5b9a0,0xf9d9ae],3)
        oval(608,66,23,23,0xffefcf)
        shape([(580,103),(603,82),(619,91),(639,72),(655,90),(655,126),(580,126)],0x655d67)
        shape([(580,107),(611,99),(631,108),(655,96),(655,126),(580,126)],0x292e3b)
    }
}

extension WindowPainter {
    func drawMilanoWindow(_ pane: CGRect, in cg: CGContext) {
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.clip(to:pane)
        cg.translateBy(x:pane.minX,y:pane.minY)
        cg.scaleBy(x:pane.width/380,y:pane.height/320)
        let p = InteriorInk(c:cg)
        if let previous { p.skyline(previous, time:time, reduced:reduced) }
        cg.setAlpha(mix)
        cg.beginTransparencyLayer(auxiliaryInfo:nil)
        p.skyline(scene,time:time,reduced:reduced)
        cg.endTransparencyLayer()
        cg.setAlpha(1)
        for x:CGFloat in [87,282] {
            p.box(x,0,9,320,0x19191d)
            p.box(x+9,0,2,320,0xab9178,0.75)
        }
        p.box(0,0,380,5,0x0e0e13,0.7)
        p.box(0,315,380,5,0x101119)
        p.shape([(128,0),(181,0),(18,319),(-36,319)],0xfff1ce,0.045)
    }
}

private extension InteriorInk {
    func skyline(_ scene:WindowScene, time:Double, reduced:Bool) {
        let night = scene.light == .night
        let evening = scene.light == .dawn || scene.light == .dusk
        let wet = scene.sky == .rain || scene.sky == .storm
        let snow = scene.sky == .snow
        let overcast = scene.sky != .clear
        let sky:[Int]
        if night { sky = [0x111833,0x253459,0x505374,0xca8b75] }
        else if overcast { sky = [0x40566b,0x82949c,0xcac4b9] }
        else if evening { sky = [0x434364,0xb36e70,0xffb36d,0xffdda1] }
        else { sky = [0x557d9b,0x9dbbc5,0xf5dfbb] }
        shade(0,0,380,320,sky)
        if night {
            for i in 0..<31 {
                let a = 0.60 + 0.33*sin(time*1.5+Double(i))
                oval(F(i*137%380),F(i*i*11%158+5),3,3,0xf5edde,a)
            }
        }
        if !overcast {
            let x:F = 211, y:F = evening ? 164 : 72
            glow(x,y,86,86,0xffdcac,night ? 0.19 : 0.47)
            if night {
                c.saveGState()
                c.addEllipse(in:CGRect(x:x-22,y:y-22,width:44,height:44))
                c.clip()
                c.addRect(CGRect(x:x-24,y:y-24,width:48,height:48))
                c.addEllipse(in:CGRect(x:x-10,y:y-28,width:40,height:40))
                c.setFillColor(color(0xffedc3))
                c.fillPath(using:.evenOdd)
                c.restoreGState()
            } else { oval(x,y,55,55,0xffedc3) }
        }
        if !night || overcast {
            for i in 0..<7 {
                let x = (time*5+Double(i*93)).truncatingRemainder(dividingBy:550)-150
                let y = F(i*51%144+21)
                box(x,y,88+F(i)*9,5,0xffefda,night ? 0.05 : 0.26,2)
                box(x+24,y-7,54,7,0xffefda,night ? 0.04 : 0.22,3)
            }
        }
        for i in 0..<19 {
            box(F(i)*21,175+F(i*41%65),24,190,night ? 0x313655 : 0x6c7480,0.74)
        }
        // Terracotta roofs and a slender spire on the horizon.
        let stone = night ? 0x22233b : 0x49535e
        box(132,150,38,126,stone)
        box(139,132,26,44,stone)
        shape([(140,134),(152,91),(165,134)],stone)
        box(151,78,2,26,stone)
        for i in 0...2 { box(137+F(i)*10,164,6,16,0xffce82,0.85,3) }
        for i in 0..<13 {
            let x = F(i)*32-9
            let y = F(209 + i*43%51)
            let facade = i%2 == 0 ? stone : (night ? 0x191b30 : 0x3a454d)
            box(x,y,33,148,facade)
            shape([(x-3,y),(x+17,y-15),(x+35,y)],facade)
            box(x+6,y-15,6,13,facade)
            for j in 0...4 {
                for k in 0...1 where (i*3+j*9+k*5)%7 < (night || evening ? 4 : 1) {
                    box(x+6+F(k)*14,y+10+F(j)*19,6,10,0xffc579,0.61+0.11*F((j+i)%4))
                }
            }
        }
        if wet || snow {
            for i in 0..<72 {
                let y = (time*(wet ? 212 : 32)+Double(i*71)).truncatingRemainder(dividingBy:350)-20
                let x = F(i*157%420) + (wet ? -y/5 : 7*sin(time+F(i)))
                if wet { stroke([(x,y),(x-4,y+17)],1.5,0xe1f5ff,0.57) }
                else { oval(x,y,5,5,0xfffdfa,0.91) }
            }
            if snow { box(0,306,380,10,0xd6e2ef) }
            let phase = time.truncatingRemainder(dividingBy:13)
            if scene.sky == .storm && !reduced && phase < 0.5 {
                box(0,0,380,320,0xe5eeff,0.16*sin(phase*2 * .pi))
            }
        }
    }
}
