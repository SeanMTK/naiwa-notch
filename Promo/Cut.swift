import AppKit

extension Film {
    func camera(_ t:D)->Lens {
        switch t {
        case ..<13.2:
            return track(t,[(0,Lens(171,24,14,-4)),(1.22,Lens(177,49,5.1,-1)),(1.68,Lens(185,51,4.65,0)),
                            (2.55,Lens(280,81,1.67,2.6)),(3.78,Lens(280,96,1.79,-1.6)),(4.94,Lens(431,158,6.5,-3)),
                            (5.42,Lens(439,163,6,0)),(6.04,Lens(534,173,4.24,3)),(6.4,Lens(539,201,3.75,4)),
                            (7.76,Lens(282,525,1.41,-1)),(8.45,Lens(254,515,1.54,0)),(9.4,Lens(255,523,1.56,0)),
                            (10.07,Lens(317,516,1.28,0)),(11.65,Lens(320,514,1.34,-1)),(12.38,Lens(512,201,2.88,3)),
                            (13.2,Lens(427,153,6.1,0))])
        case ..<21.6:
            return track(t,[(13.2,Lens(427,153,6.1)),(13.91,Lens(434,167,6.8,1.5)),(14.94,Lens(361,168,8.4,-1.6)),
                            (16.3,Lens(355,169,10,0)),(17.05,Lens(359,166,10.65,0)),(18.36,Lens(427,151,7.3,1)),
                            (18.88,Lens(430,139,24,0)),(19.64,Lens(430,139,25.5,0)),(20.23,Lens(388,128,6.35,0)),(21.6,Lens(394,130,6.85,0))])
        case ..<24:return track(t,[(21.6,Lens(218,160,7.4,2)),(22.62,Lens(272,146,4.68,0)),(24,Lens(278,140,4.92,-1))])
        case ..<27.6:return track(t,[(24,Lens(123,107,4.1,-3)),(25.24,Lens(96,95,5.68,0)),(26.97,Lens(108,89,6.2,0)),(27.6,Lens(115,94,5.74,0))])
        case ..<31.2:return track(t,[(27.6,Lens(280,116,1.8,2)),(28.93,Lens(379,137,3.28,0)),(29.18,Lens(380,137,3.3,0)),(30.11,Lens(133,131,4,-2)),(31.2,Lens(133,129,5.3,0))])
        case ..<33.6:return track(t,[(31.2,Lens(288,142,4.4,-3)),(32.13,Lens(288,140,5.42,0)),(33.6,Lens(288,138,5.86,1))])
        case ..<37.2:return track(t,[(33.6,Lens(182,110,2.68,2)),(34.84,Lens(280,160,3.65,0)),(36.35,Lens(273,142,2.06,-2.5)),(37.2,Lens(280,97,1.74,0))])
        case ..<44.4:return track(t,[(37.2,Lens(280,97,1.74,0)),(38.72,Lens(280,102,1.82,0)),(39.62,Lens(278,109,1.77,0)),(40.09,Lens(318,123,2.44,-1)),(40.95,Lens(121,137,3.94,-2)),(42.04,Lens(93,135,5.34,0)),(43.45,Lens(95,143,5.9,1)),(44.4,Lens(280,97,1.68,0))])
        default:return Lens(280,95,1.68)
        }
    }
    func copy(_ c:CGContext,_ t:D){
        func title(_ a:D,_ b:D,_ en:String,_ zh:String,_ y:D,_ bright:Bool=false,_ size:D=68){
            guard t>=a && t<b else{return}
            let s=ramp(t,a,a+0.32),alpha=s*(1-ramp(t,b-0.28,b))
            c.saveGState();defer{c.restoreGState()}
            c.setAlpha(alpha);c.beginTransparencyLayer(auxiliaryInfo:nil)
            if y>900 {
                grad(c,P(x:0,y:y-340),P(x:0,y:1440),[col(bright ? 0x192a27:0xfff7e6,0),col(bright ? 0x172522:0xfff7e6,0.62),col(bright ? 0x0d1b1a:0xfff7e6,0.90)])
            }
            label(en,540,y-73+20*(1-s),23,bright ? 0xf6c876:0x936827,"AvenirNext-DemiBold",5.1)
            label(zh,540,y+12+37*(1-s),size,bright ? 0xfff8e9:0x273c36,"Songti SC Bold",3)
            c.endTransparencyLayer()
        }
        title(0.07,1.92,"NAIFROG    /    macOS","我的刘海里，住了只蛙",1240,true,66)
        title(2.12,4.11,"A ROOM OF ITS OWN","鼠标一靠近，就到家了",245,false,64)
        title(5.25,7.24,"AWAY FROM KEYBOARD","离开太久？",1244,true)
        title(7.64,9.86,"KNOCK  KNOCK","它会跑出来敲敲你",1250,true)
        title(13.52,16.13,"WATER BREAK","到了喝水时间",1225,true)
        title(17.22,18.82,"YOUR TURN","它喝完了，你呢？",1235,true)
        title(21.63,23.96,"STRETCH","坐久了，一起动动",1234,true)
        title(24,27.52,"TO-DO","划掉一件小事",1228,true)
        title(27.62,31.18,"FOCUS","留半小时给自己",1240,true)
        title(33.61,37.16,"NOW PLAYING","点一下，听首歌",1241,true,65)
        title(37.24,38.8,"DAYLIGHT","从白天",226)
        title(39.01,40.18,"MILANO","到夜里",219,true)
        title(41.27,44.17,"GOOD NIGHT","明天见，晚安",1235,true)
    }
    func render(_ c:CGContext,_ t:D) {
        let nightMode=t>=39
        let q=camera(t)
        let shake=[8.63,9.19].reduce(0.0){ r,a in let u=t-a;return r+(u<0 ? 0:sin(u*47)*exp(-u*17)) }
        let dark=nightMode ? 1.0:ramp(t,38.42,39.42)
        grad(c,.zero,P(x:350,y:1440),[col(0xfffcf2),col(0xf5e9ce),col(0xf0c596)])
        if dark>0 {
            c.saveGState();c.setAlpha(dark)
            grad(c,P(x:270,y:0),P(x:700,y:1040),[col(0x11151f),col(0x45312c),col(0x986036)])
            c.restoreGState()
        }
        if t<44.78 {
            c.saveGState()
            c.translateBy(x:540+12*shake,y:720+8*shake)
            c.rotate(by:q.roll * .pi/180)
            let zoom=q.z*(1+0.023*shake)
            c.scaleBy(x:zoom,y:zoom);c.translateBy(x:-q.x,y:-q.y)
            room.waterBreak=nil;room.reminderConfirmation=nil;room.bedtimeSleep=nil;room.dumbbellFly=nil;room.focusCelebration=nil;room.onStage=false;room.updateBreakout(nil)
            let u=t-4.8
            var show=BreakoutShow()
            if u>=6.94 {show.requestReturn(at:6.94)}
            let stage=BreakoutStage(size:CGSize(width:860,height:950),doorway:P(x:698,y:206),smallHeight:208*room.roomLayout.scale)
            let f=show.frame(at:max(0,u),stage:stage)
            let away=u>=0 && u<8.14
            if away {
                room.onStage=true
                if f.hopTime != nil {room.updateBreakout(f)}
            }
            if t>=13.2 && t<18.44 {
                let a=t-13.2
                room.waterBreak=WaterBreak(at:a<2 ? a*1.8:a<3.84 ? 3.6+(a-2)*1.33:6.047+(a-3.84)*2.82)
            }
            if t>=18.93 && t<21.6 {
                room.reminderConfirmation = .init(kind:.water,elapsed:(t-18.93)*0.46,dismissElapsed:t<21.12 ? nil:t-21.12)
            }
            if t>=21.6 && t<24 {
                let gap=room.roomLayout.gapUnits
                room.dumbbellFly=DumbbellFly(at:DumbbellFly(at:0,gapUnits:gap).tRep1LiftEnd-0.97+(t-21.6)*1.13,gapUnits:gap)
            }
            if t>=31.2 && t<33.6 {room.focusCelebration = .init(time:1.1+(t-31.2)*1.11,label:"专注 30 分钟完成 ✦")}
            if t>=39.53 {
                let gap=room.roomLayout.gapUnits
                let pose=BedtimeSleep(stage:.goToBed,time:0,gapUnits:gap)
                let arrival=pose.tA_HopBedEnd
                let progress=t<41.1 ? (t-39.53)/1.57*arrival : arrival+min(1,(t-41.1)/1.06)*(pose.goToBedDuration-arrival)
                room.bedtimeSleep=BedtimeSleep.fullDemo(at:progress+max(0,t-42.16),gapUnits:gap)
            }
            let opening=away ? 1-ramp(u,1.57,1.91)+ramp(u,7.26,7.56):ramp(t,1.5,2.16)
            display(c,t,nightMode,opening,away)
            if t>38.53 && t<39.47 {
                let sweep = 670 - 780*ramp(t,38.53,39.47)
                c.saveGState();c.clip(to:R(x:nightMode ? -500:sweep,y:-50,width:nightMode ? sweep+500:1100-sweep,height:1500))
                display(c,t,!nightMode,opening,away);c.restoreGState()
            }
            if away && f.hopTime==nil {
                c.saveGState();c.translateBy(x:-150,y:0)
                BreakoutDrawing(f).draw(in:c,bounds:R(origin:.zero,size:stage.size));c.restoreGState()
            }
            if t<2.56 {
                let a=ramp(t,0.58,1.25)
                cursor(c,255-83*a,119-99*a,t-1.5,a*(1-ramp(t,1.56,2.01)),0.9)
            }
            func tap(_ when:D,_ x:D,_ y:D,_ size:D=0.9){
                let dt=t-when, m=1-ramp(dt,-0.74,-0.08)
                if dt > -0.74 && dt<0.52 {cursor(c,x+55*m+16*ramp(dt,0.15,0.59),y+31*m+17*ramp(dt,0.18,0.56),dt,ramp(dt,-0.74,-0.48)*(1-ramp(dt,0.17,0.52)),size)}
            }
            tap(11.74,291,531,2.55);tap(21.12,393,98,0.65);tap(25.2,45,82,0.82);tap(29.05,393,154,1.1);tap(34.83,280,179,1.12)
            c.restoreGState()
            copy(c,t)
        }
        if t>44.32 {
            let a=ramp(t,44.32,44.84)
            c.saveGState();c.setAlpha(a)
            grad(c,P(x:200,y:80),P(x:800,y:1440),[col(0x161922),col(0x272124),col(0x161823)])
            c.restoreGState()
            let shift=1-ramp(t,44.48,45.36)
            c.saveGState();c.translateBy(x:540,y:541+80*shift)
            let d=0.78+0.22*(1-shift)+0.055*sin((t-45.36)*4)*exp(-max(0,t-45.36)*2)
            c.scaleBy(x:d,y:d)
            let w=161*art.head.size.width/art.head.size.height
            art.head.draw(in:R(x:-w/2,y:-80,width:w,height:161),from:.zero,operation:.sourceOver,fraction:1-shift,respectFlipped:true,hints:[.interpolation:NSImageInterpolation.none])
            c.restoreGState()
            let k=ramp(t,44.79,45.5)
            label("奶蛙",540,747+32*(1-k),110,0xfff6e4,"Songti SC Bold",14,k)
            label("N A I F R O G",540,861,26,0xfed27d,"AvenirNext-DemiBold",4,k)
            label("住在 Mac 刘海里的小伙伴",540,1003,38,0xfff6e4,"PingFangSC-Regular",3,ramp(t,45.16,45.83))
        }
    }
}
