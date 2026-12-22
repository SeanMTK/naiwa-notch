import AVFoundation
import AppKit
func savePNG(_ image:CGImage,_ path:String)throws {
    try NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:path))
}
@main struct Export {
    @MainActor static func main() throws {
        let film=try Film(), args=CommandLine.arguments
        if args.count>1 && args[1]=="cover" {try savePNG(film.coverImage(),"../奶蛙宣传片/奶蛙-封面.png");return}
        if args.count<2 || args[1] != "movie" {
            let times=args.dropFirst().compactMap(Double.init)
            let ts=times.isEmpty ? [0.5,1.45,2.86,4.91,5.82,6.7,7.53,8.74,9.33,10.53,12.38,13.82,15.62,16.61,17.85,18.89,19.53,20.92,21.23,22.8,24.85,26.15,27.91,28.96,30.54,32.17,34.8,36.44,37.94,39.53,40.73,42.29,43.35,44.15,45.23,47.0] : times
            let n=ts.count==1 ? 1:6, w=ts.count==1 ? 1080:228,h=w*4/3
            let sheet=bitmap(w*n,h*((ts.count+n-1)/n)){c in
                for (i,t) in ts.enumerated(){
                    autoreleasepool{
                        let pic=bitmap(w,h){box in
                            box.scaleBy(x:D(w)/1080,y:D(w)/1080);film.render(box,t)
                        }
                        blit(c,pic,R(x:w*(i%n),y:h*(i/n),width:w,height:h))
                    }
                }
            }
            try savePNG(sheet,"build/promo/sample.png")
            return
        }
        let url=URL(fileURLWithPath:args[2])
        let writer=try AVAssetWriter(outputURL:url,fileType:.mp4)
        writer.shouldOptimizeForNetworkUse=true
        let w=1080,h=1440
        let settings:[String:Any]=[AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:w,AVVideoHeightKey:h,AVVideoCompressionPropertiesKey:[AVVideoAverageBitRateKey:9600000,AVVideoExpectedSourceFrameRateKey:30,AVVideoMaxKeyFrameIntervalKey:60,AVVideoProfileLevelKey:AVVideoProfileLevelH264HighAutoLevel]]
        let video=AVAssetWriterInput(mediaType:.video,outputSettings:settings)
        let pool=AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:video,sourcePixelBufferAttributes:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,kCVPixelBufferWidthKey as String:w,kCVPixelBufferHeightKey as String:h,kCVPixelBufferIOSurfacePropertiesKey as String:[:] as [String:Any]])
        writer.add(video)
        let audio=AVAssetWriterInput(mediaType:.audio,outputSettings:[AVFormatIDKey:kAudioFormatMPEG4AAC,AVSampleRateKey:48000,AVNumberOfChannelsKey:2,AVEncoderBitRateKey:192000])
        writer.add(audio)
        let asset=AVURLAsset(url:URL(fileURLWithPath:"build/promo/score.wav"))
        let reader=try AVAssetReader(asset:asset)
        let source=AVAssetReaderTrackOutput(track:asset.tracks(withMediaType:.audio)[0],outputSettings:[AVFormatIDKey:kAudioFormatLinearPCM])
        reader.add(source)
        guard reader.startReading(),writer.startWriting() else {fatalError("AVAsset setup failed")}
        writer.startSession(atSourceTime:.zero)
        let done=DispatchGroup();done.enter()
        DispatchQueue.global().async {
            while let buffer=source.copyNextSampleBuffer() {
                while !audio.isReadyForMoreMediaData && writer.status == .writing {Thread.sleep(forTimeInterval:0.003)}
                precondition(audio.append(buffer))
            }
            audio.markAsFinished();done.leave()
        }
        let start=Date()
        for i in 0..<1440 {
            autoreleasepool {
                while !video.isReadyForMoreMediaData && writer.status == .writing {Thread.sleep(forTimeInterval:0.002)}
                var buf:CVPixelBuffer?
                precondition(CVPixelBufferPoolCreatePixelBuffer(nil,pool.pixelBufferPool!,&buf)==kCVReturnSuccess)
                let b=buf!
                CVPixelBufferLockBaseAddress(b,[])
                let ctx=CGContext(data:CVPixelBufferGetBaseAddress(b),width:w,height:h,bitsPerComponent:8,bytesPerRow:CVPixelBufferGetBytesPerRow(b),space:space,bitmapInfo:CGBitmapInfo.byteOrder32Little.rawValue|CGImageAlphaInfo.premultipliedFirst.rawValue)!
                ctx.translateBy(x:0,y:D(h));ctx.scaleBy(x:1,y:-1)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx,flipped:true)
                film.render(ctx,D(i)/30)
                NSGraphicsContext.restoreGraphicsState()
                CVPixelBufferUnlockBaseAddress(b,[])
                if !pool.append(b,withPresentationTime:CMTime(value:Int64(i),timescale:30)) {fatalError("\(String(describing:writer.error))")}
            }
            if i%90==0 {print(i,Date().timeIntervalSince(start));fflush(stdout)}
        }
        video.markAsFinished();done.wait()
        done.enter();writer.finishWriting{done.leave()};done.wait()
        precondition(writer.status == .completed && reader.status == .completed)
        print("Rendered",url.path)
    }
}
