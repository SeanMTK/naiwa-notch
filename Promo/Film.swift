import AppKit

@MainActor final class Film {
    let day=lake(false), night=lake(true)
    let art:RoomArtwork, room:RoomCanvas
    let timer:FocusTimer, focus:FocusView, music=MusicView()
    let rows:[TodoRowView], strike=FrogStrikeOverlayView()
    let keys:[StyledPillButton]
    var cover:Data?
    init() throws {
        let a = try RoomArtwork(studyRoom:URL(fileURLWithPath:"Art/Scenes/奶蛙小房间-双状态概念稿.png"),
                                frog:URL(fileURLWithPath:"Art/Characters/naifrog/references/奶蛙-低像素角色小样.png"))
        art=a
        let metrics=NotchMetrics(screenFrame:R(x:0,y:0,width:1440,height:900),centerX:720,camera:CGSize(width:190,height:32),roomSize:.regular)
        room=RoomCanvas(metrics:metrics,artwork:a)
        let store=TodoStore(fileURL:URL(fileURLWithPath:"build/promo/sample.json"))
        timer=FocusTimer(defaults:UserDefaults(suiteName:"film.naifrog.demo")!,uptime:{filmTime},playSound:{_ in})
        focus=FocusView(timer:timer,todoStore:store,frogImage:a.fullFrog)
        focus.frame=R(x:12,y:32,width:536,height:204);focus.applyTheme(.cozyRoom)
        music.frame=focus.frame
        rows=["给奶蛙画一轮月亮","把样片发给朋友看看","去河边吹风"].enumerated().map { i,title in
            let item=TodoItem(id:UUID(),title:title,isCompleted:false,createdAt:Date(),dayKey:"demo")
            let row=TodoRowView(item:item)
            row.frame=R(x:30,y:67+i*31,width:238,height:31)
            return row
        }
        strike.frame=R(x:0,y:0,width:560,height:236)
        keys=[StyledPillButton.IconKind.clock,.todo,.bell,.music,.gear,.backChevron].enumerated().map { i,k in
            let b=StyledPillButton();b.iconKind=k;b.frame=R(x:[22,53,84,115,512,460][i],y:5,width:26,height:22)
            return b
        }
        room.layout()
        let tile=bitmap(360,360){c in
            blit(c,day,R(x:-727,y:-259,width:1500,height:1500))
            label("LAKE",180,201,68,0xffffff,"Baskerville",8)
        }
        cover=NSBitmapImageRep(cgImage:tile).representation(using:.png,properties:[:])
    }
    func view(_ v:NSView,_ c:CGContext) {
        guard !v.isHidden else{return}
        c.saveGState();c.translateBy(x:v.frame.minX,y:v.frame.minY)
        v.layout();v.draw(v.bounds)
        for child in v.subviews {view(child,c)}
        c.restoreGState()
    }
    func pages(_ c:CGContext,_ t:D,_ dark:Bool) {
        let todo=t>=24 && t<27.6, clock=t>=27.6 && t<31.2, song=t>=33.6 && t<37.2
        let theme:AppTheme=dark ? .darkNotch:.cozyRoom
        if room.theme != theme { room.theme=theme;room.layout() }
        room.windowPainter.setScene(.init(light:dark ? .night:.day,sky:.clear))
        room.windowPainter.time=t
        let p=theme.palette
        plate(c,R(x:0,y:0,width:560,height:236),0,p.canvasBG.cgColor)
        if todo {
            PaperAppearance.draw(in:room.bounds)
            label("今日计划",56,52,12,0x382714)
            label(t<25.2 ? "0 / 3":"1 / 3",241,52,10,0x705839)
            plate(c,R(x:30,y:65,width:238,height:2),0,PaperAppearance.ink.cgColor)
            let u=ramp(t,25.2,26.87)
            for (i,base) in rows.enumerated(){
                var item=base.item;item.isCompleted=i==0 && t>=25.2
                let row=TodoRowView(item:item);row.frame=base.frame
                row.update(item:item,theme:theme,strikeProgress:i==0 ? u:0,isAnimatingStrike:i==0 && u>0 && u<1)
                view(row,c)
            }
            let r=rows[0]; r.layout();let line=r.strikethroughLinePoints()
            strike.activeFrames=[FrogStrikeFrame(itemID:r.item.id,lineStart:P(x:r.frame.minX+line.start.x,y:r.frame.midY),lineEnd:P(x:r.frame.minX+line.end.x,y:r.frame.midY),progress:u)]
            view(strike,c)
        } else if clock {
            filmTime=100+ramp(t,29.08,31.17)*1799.95
            if t>=29.05 && !timer.state.isActive { let now=filmTime;filmTime=100;timer.start();filmTime=now }
            timer.tick();focus.reload();view(focus,c)
        } else if song {
            filmTime=t
            music.update(MusicTrack(player:.apple,title:"Lake, at Six",artist:"Naifrog",playing:t>=34.83,duration:48,elapsed:max(0,t-34.83),artwork:cover))
            view(music,c)
        } else { room.draw(room.bounds) }
        plate(c,R(x:0,y:0,width:560,height:32),0,p.topBarBG.cgColor)
        let active=todo ? 1:clock ? 0:song ? 3:-1
        for (i,k) in keys.enumerated() where i<5 || active>=0 {
            k.textColor=p.primaryText;k.bgColor=i==active ? p.focusAccent:p.cardBG
            k.borderWidth=dark ? 0:1;k.borderColor=p.border;k.cornerRadius=dark ? 6:3
            view(k,c)
        }
        plate(c,R(x:185,y:-12,width:190,height:44),10,col(0x070709))
    }
    func display(_ c:CGContext,_ t:D,_ dark:Bool,_ open:D,_ away:Bool){
        let rect=R(x:-440,y:0,width:1440,height:1200)
        c.saveGState()
        c.setShadow(offset:CGSize(width:0,height:8),blur:50,color:col(0,0.3))
        plate(c,rect.insetBy(dx:-14,dy:-14),37,col(0x8e9091)); c.restoreGState()
        plate(c,rect.insetBy(dx:-13.2,dy:-13.2),36,col(0xe8e7e2))
        plate(c,rect.insetBy(dx:-12,dy:-12),35,col(0x252527))
        plate(c,rect.insetBy(dx:-10,dy:-10),33,col(0x070709))
        c.saveGState()
        c.addPath(CGPath(roundedRect:rect,cornerWidth:23,cornerHeight:23,transform:nil));c.clip()
        blit(c,dark ? night:day,R(x:-470+sin(t/4)*20,y:0,width:1500,height:1500))
        plate(c,R(x:-440,y:0,width:1440,height:32),0,col(dark ? 0:0xffffff,0.27))
        let ink=dark ? 0xffffff:0x213736
        label("Finder      文件      编辑      显示      前往      窗口      帮助",-232,16,13,ink)
        label(dark ? "98%      22:00":"98%      10:00",917,16,13,ink)
        c.restoreGState()
        let w=270+open*290, h=32+204*open
        let shape=CGPath(roundedRect:R(x:280-w/2,y:-25,width:w,height:h+25),cornerWidth:10+open*14,cornerHeight:10+open*14,transform:nil)
        c.saveGState()
        c.clip(to:R(x:-60,y:0,width:680,height:480))
        c.setShadow(offset:CGSize(width:0,height:6),blur:18,color:col(0,0.26))
        c.addPath(shape);c.setFillColor(col(0x070709));c.fillPath()
        c.restoreGState()
        c.saveGState();c.addPath(shape);c.clip();c.clip(to:R(x:-1,y:0,width:562,height:236))
        if open>0.01 {
            c.saveGState()
            c.translateBy(x:280,y:0);c.scaleBy(x:w/560,y:h/236);c.translateBy(x:-280,y:0)
            pages(c,t,dark);c.restoreGState()
        } else if !away {
            let w=18*art.head.size.width/art.head.size.height
            art.head.draw(in:R(x:168-w/2,y:7,width:w,height:18),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:[.interpolation:NSImageInterpolation.none])
        }
        c.restoreGState()
        c.setFillColor(col(0x15161B));c.fillEllipse(in:R(x:276,y:12,width:8,height:8))
        c.setFillColor(col(0x292D3B));c.fillEllipse(in:R(x:278,y:13,width:3,height:3))
    }
}
