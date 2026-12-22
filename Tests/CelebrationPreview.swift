import AppKit
import ImageIO

// Offline capture of the actual room renderer, without starting any system integrations.
@main struct CelebrationPreview {
    @MainActor static func main() throws {
        let art = try RoomArtwork(studyRoom: URL(fileURLWithPath: "Art/Scenes/奶蛙小房间-双状态概念稿.png"),
                                  frog: URL(fileURLWithPath: "Art/Characters/naifrog/references/奶蛙-低像素角色小样.png"))
        let metrics = NotchMetrics(screenFrame: CGRect(x:0,y:0,width:1440,height:900), centerX:720,
                                   camera: CGSize(width:190,height:32), roomSize:.regular)
        let room = RoomCanvas(metrics:metrics, artwork:art)
        room.layout()
        let url = URL(fileURLWithPath:"build/庆祝预览.gif")
        let count = Int(FocusCelebrationState.duration * 25)
        let dest = CGImageDestinationCreateWithURL(url as CFURL,"com.compuserve.gif" as CFString,count,nil)!
        CGImageDestinationSetProperties(dest,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
        for frame in 0..<count {
            try autoreleasepool {
                let context = CGContext(data:nil,width:1120,height:408,bitsPerComponent:8,bytesPerRow:0,
                                        space:CGColorSpace(name: CGColorSpace.sRGB)!,
                                        bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
                context.translateBy(x:0,y:472)
                context.scaleBy(x:2,y:-2)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext:context,flipped:true)
                room.focusCelebration = .init(time:Double(frame)/25,label:"专注 30 分钟完成 ✦")
                room.draw(room.bounds)
                NSGraphicsContext.restoreGraphicsState()
                let image = context.makeImage()!
                if [0,14,28,32,36,75,115].contains(frame) {
                    let data = NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])!
                    try data.write(to:URL(fileURLWithPath:"build/pose-\(frame).png"))
                }
                CGImageDestinationAddImage(dest,image,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:0.04]] as CFDictionary)
            }
        }
        precondition(CGImageDestinationFinalize(dest))
        precondition(CGImageSourceGetCount(CGImageSourceCreateWithURL(url as CFURL,nil)!) == count)
        print("PASS 130 frames, 25 fps")
    }
}
