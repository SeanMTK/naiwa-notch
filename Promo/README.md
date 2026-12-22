# 奶蛙 · 刘海里住了只奶蛙

48 秒，1080 × 1440，30 fps，H.264 + AAC。成片和封面在项目同级的 `奶蛙宣传片` 文件夹。

在 `奶蛙项目` 根目录执行以下命令。需要带 AppKit、AVFoundation 和 Swift 编译器的 macOS，以及装有 NumPy 的 Python 3。导出和检查需要本机音视频编解码服务。每次导出视频请使用新的目标文件名。

```sh
bash Promo/build.sh
python3 Promo/score.py
build/promo/Film
build/promo/Film cover
build/promo/Film movie build/promo/review.mp4
xcrun swiftc -module-cache-path build/ModuleCache Promo/check/inspect.swift -o build/promo/Inspect
build/promo/Inspect build/promo/review.mp4
```

- `Cut.swift` 控制分镜、镜头中心、放大倍数、转角、变速和字幕。只看指定时间可运行 `build/promo/Film 18.88 19.55 20.92`。预览写到 `build/promo/sample.png`，只传一个时间可输出原尺寸。
- `Film.swift` 调用项目的房间、动作、计时器、待办行、划线和音乐控件。桌面、菜单、待办列表外围、鼠标和相机为宣传片单独绘制。内容为演示数据，不读取个人日历、任务和播放器。深浅小屋的横扫是影片转场。
- `build.sh` 只在 `build/promo` 内生成用于拍摄的 Swift 副本，开放待办行和天气时钟、替换音乐时钟、固定演示预计结束时间。它不改动 App 和 Core 源文件。
- `score.py` 合成双声道配乐与拟音。敲击声取自 `App/KnockSound.swift` 的频率和衰减设置，落在 8.63 和 9.19 秒。调整离席镜头时注意同步调整音效。
- `Cover.swift` 输出同名封面，再次运行会覆盖封面。`check/inspect.swift` 解码整片，核对时间戳和音频长度，输出 `build/promo/check.png`。
