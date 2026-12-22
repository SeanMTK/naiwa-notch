import AppKit

typealias D = Double
typealias R = CGRect
typealias P = CGPoint
let space = CGColorSpace(name:CGColorSpace.sRGB)!
var filmTime = 0.0
func ramp(_ t:D, _ a:D, _ b:D)->D { let v = min(1,max(0,(t-a)/(b-a)));return v*v*(3-2*v) }
func mixD(_ a:D,_ b:D,_ m:D)->D { a+(b-a)*m }
func col(_ rgb:Int,_ a:D = 1)->CGColor { NSColor.hex(rgb,alpha:a).cgColor }
func plate(_ c:CGContext,_ rect:R,_ radius:D,_ color:CGColor){
    c.setFillColor(color); c.addPath(CGPath(roundedRect:rect,cornerWidth:radius,cornerHeight:radius,transform:nil));c.fillPath()
}
func grad(_ c:CGContext,_ p:P,_ q:P,_ colors:[CGColor]){
    c.drawLinearGradient(CGGradient(colorsSpace:space,colors:colors as CFArray,locations:nil)!, start:p,end:q, options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
}
func blit(_ c:CGContext,_ im:CGImage,_ r:R) {
    c.saveGState();c.translateBy(x:r.minX,y:r.maxY);c.scaleBy(x:1,y:-1)
    c.draw(im,in:R(origin:.zero,size:r.size));c.restoreGState()
}
func bitmap(_ w:Int,_ h:Int,_ draw:(CGContext)->Void)->CGImage {
    let c=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.translateBy(x:0,y:D(h));c.scaleBy(x:1,y:-1)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current=NSGraphicsContext(cgContext:c,flipped:true)
    draw(c);NSGraphicsContext.restoreGraphicsState();return c.makeImage()!
}
func label(_ txt:String,_ x:D,_ y:D,_ size:D,_ color:Int,_ style:String="",_ kern:D=0, _ alpha:D=1){
    let font = NSFont(name:style,size:size) ?? NSFont.systemFont(ofSize:size,weight:.semibold)
    let attrs:[NSAttributedString.Key:Any]=[.font:font,.foregroundColor:NSColor.hex(color,alpha:alpha),.kern:kern]
    let dim=(txt as NSString).size(withAttributes:attrs)
    (txt as NSString).draw(at:P(x:x-dim.width/2+kern/2,y:y-dim.height/2),withAttributes:attrs)
}
// A continuous, two-exposure desktop illustration. The lake and its reflection
// share the same silhouette even through the change of light.
func lake(_ dark:Bool)->CGImage {
    bitmap(3000,3000){ c in
        c.scaleBy(x:2,y:2)
        var state:UInt64=931
        func rand()->D { state = state &* 6364136223846793005 &+ 1;return D(state >> 32)/4294967296 }
        let sky = dark ? [0x11131F,0x343650,0xAC6551] : [0xABD7DA,0xFDF3D9,0xFFD596]
        grad(c,.zero,P(x:0,y:600),sky.map{col($0)})
        if dark {
            for _ in 0..<1000 { c.setFillColor(col(0xffe8cd,rand()*0.85));c.fillEllipse(in:R(x:rand()*1500,y:rand()*500,width:1.5,height:1.5)) }
        }
        c.saveGState();c.setShadow(offset:.zero,blur:90,color:col(0xffd584,0.94));c.setFillColor(col(dark ? 0xffedbb:0xfff9db))
        c.fillEllipse(in:R(x:899,y:275,width:119,height:119));c.restoreGState()
        let tones = dark ? [0x664451,0x423445,0x242638,0x15192B,0x0c101e] : [0xE6C79F,0xA4BAB0,0x659592,0x3F7677,0x194B50]
        for j in 0...4 {
            let k = D(j)
            c.beginPath();c.move(to:P(x:0,y:640))
            for i in 0...1500 {
                let x = D(i), v=x*0.011+k*3
                let z=390+k*53+sin(v)*44+sin(v*2.3)*17+cos(v*4.1)*8+sin(v*13)*2
                let y=z + (rand()-0.5)*(j>1 ? 5:2)
                c.addLine(to:P(x:x,y:y))
                if j>1 && rand()<0.28 {
                    let h = (2+rand()*10)*(k-1.5)
                    c.addLine(to:P(x:x+1.4,y:y-h)); c.addLine(to:P(x:x+2.5,y:y))
                }
            }
            c.addLine(to:P(x:1500,y:650)); c.closePath(); c.setFillColor(col(tones[j]));c.fillPath()
        }
        c.saveGState();c.clip(to:R(x:0,y:609,width:1500,height:891))
        grad(c,P(x:0,y:609),P(x:0,y:1180),(dark ? [0x514354,0x151727,0x0B0F1B] : [0xB3CDC2,0x508984,0x1D474D]).map{col($0)})
        for _ in 0..<5200 {
            let y=rand(), x=rand()
            let glow=abs(x*1500-959)<(32+y*140)*rand()
            c.setFillColor(col(glow ? 0xFFE2A0:0xf3f6ed,rand()*(glow ? 0.95:0.16)))
            c.fill(R(x:x*1500,y:609+y*y*900,width:rand()*38,height:0.4+y))
        }
        c.restoreGState()
    }
}
func cursor(_ c:CGContext,_ x:D,_ y:D,_ elapsed:D,_ alpha:D=1,_ size:D=1){
    guard alpha>0 else{return}
    c.saveGState();defer{c.restoreGState()}
    c.translateBy(x:x,y:y);c.scaleBy(x:size,y:size);c.setAlpha(alpha)
    if elapsed>=0 && elapsed<0.42 {
        let p=elapsed/0.42, r=6+24*(1-pow(1-p,2))
        c.setLineWidth(2-p);c.setStrokeColor(col(0xffae12,1-p))
        c.strokeEllipse(in:R(x:-r,y:-r,width:r*2,height:r*2))
    }
    let s=1-0.19*max(0,1-abs(elapsed)/0.135)
    c.scaleBy(x:s,y:s);c.setShadow(offset:CGSize(width:0,height:1),blur:4,color:col(0,0.25))
    c.move(to:.zero)
    for (a,b) in [(0,18),(4.5,13.6),(8,21),(11.5,19.3),(8,12),(14.6,12.2)] {c.addLine(to:P(x:a,y:b))}
    c.closePath();c.setLineJoin(.round);c.setStrokeColor(col(0xffffff));c.setFillColor(col(0x111514));c.setLineWidth(1.35);c.drawPath(using:.fillStroke)
}
struct Lens {
    let x,y,z,roll:D
    init(_ x:D,_ y:D,_ z:D,_ roll:D=0){self.x=x;self.y=y;self.z=z;self.roll=roll}
    func tween(_ b:Lens,_ v:D)->Lens {Lens(mixD(x,b.x,v),mixD(y,b.y,v),mixD(z,b.z,v),mixD(roll,b.roll,v))}
}
func track(_ t:D,_ keys:[(D,Lens)])->Lens {
    var prev=keys[0]
    for next in keys.dropFirst(){
        if t<next.0 {return prev.1.tween(next.1,ramp(t,prev.0,next.0))}
        prev=next
    }
    return prev.1
}
