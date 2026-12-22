import AVFoundation
import AppKit
let url=URL(fileURLWithPath:CommandLine.arguments[1])
let film=AVURLAsset(url:url)
let vt=film.tracks(withMediaType:.video)[0], at=film.tracks(withMediaType:.audio)[0]
print("tracks",vt.naturalSize,vt.nominalFrameRate,vt.timeRange.duration.seconds,at.timeRange.duration.seconds,at.estimatedDataRate)
let reader=try AVAssetReader(asset:film)
let v=AVAssetReaderTrackOutput(track:vt,outputSettings:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA])
let a=AVAssetReaderTrackOutput(track:at,outputSettings:[AVFormatIDKey:kAudioFormatLinearPCM,AVLinearPCMBitDepthKey:16,AVLinearPCMIsFloatKey:false,AVLinearPCMIsNonInterleaved:false])
reader.add(v);reader.add(a)
precondition(reader.startReading())
var count=0, samples=0, levels=[Double](repeating:0,count:481)
let times=[24,91,170,195,261,322,368,467,497,566,582,629,694,783,862,925,961,1043,1169,1184,1255,1302,1350,1438]
let c=CGContext(data:nil,width:1200,height:1064,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
while let b=v.copyNextSampleBuffer() {
    let pts=CMSampleBufferGetPresentationTimeStamp(b).seconds
    precondition(abs(pts-Double(count)/30)<0.001)
    if let i=times.firstIndex(of:count){
        let pix=CMSampleBufferGetImageBuffer(b)!
        CVPixelBufferLockBaseAddress(pix,.readOnly)
        let cg=CGContext(data:CVPixelBufferGetBaseAddress(pix),width:1080,height:1440,bitsPerComponent:8,bytesPerRow:CVPixelBufferGetBytesPerRow(pix),space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo.byteOrder32Little.rawValue|CGImageAlphaInfo.premultipliedFirst.rawValue)!
        c.interpolationQuality = .high
        c.draw(cg.makeImage()!,in:CGRect(x:(i%6)*200,y:1064-(i/6+1)*266,width:200,height:266))
        CVPixelBufferUnlockBaseAddress(pix,.readOnly)
    }
    count+=1
}
while let b=a.copyNextSampleBuffer(){
    let data=CMSampleBufferGetDataBuffer(b)!
    let length=CMBlockBufferGetDataLength(data)
    var buf=[Int16](repeating:0,count:length/2)
    CMBlockBufferCopyDataBytes(data,atOffset:0,dataLength:length,destination:&buf)
    for value in buf { levels[samples/9600]=max(levels[samples/9600],abs(Double(value))/32768);samples+=1 }
}
print("read complete",reader.status == .completed,"frames",count,"audio",Double(samples)/96000,"peak",levels.max()!,"knocks",levels[86],levels[91],"empty intervals",levels.prefix(479).filter{$0 < 0.001}.count)
precondition(reader.status == .completed && count==1440 && abs(Double(samples)/96000-48)<0.05)
try NSBitmapImageRep(cgImage:c.makeImage()!).representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/promo/check.png"))
