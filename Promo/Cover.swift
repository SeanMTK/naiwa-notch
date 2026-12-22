import AppKit
extension Film {
    func coverImage()->CGImage {
        bitmap(1080,1440){ c in
            grad(c,.zero,P(x:470,y:860),[col(0xfffcf3),col(0xfdebc5)])
            c.saveGState()
            c.translateBy(x:540,y:353);c.scaleBy(x:1.64,y:1.64);c.translateBy(x:-280,y:0)
            room.onStage=true
            display(c,3,false,1,true)
            c.restoreGState()
            label("NAIFROG     /     macOS",540,105,28,0x986527,"AvenirNext-DemiBold",6)
            label("刘海里住了只奶蛙",540,213,104,0x223d37,"Songti SC Bold",6)
            c.saveGState()
            c.translateBy(x:34,y:524)
            let stage=BreakoutStage(size:CGSize(width:1080,height:920),doorway:.zero,smallHeight:60)
            let pose=BreakoutShow().frame(at:3.951,stage:stage)
            BreakoutDrawing(pose).draw(in:c,bounds:R(origin:.zero,size:stage.size))
            c.restoreGState()
        }
    }
}
