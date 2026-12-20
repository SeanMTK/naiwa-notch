# 奶蛙小屋 (naiwa-notch)

一只住在 macOS 刘海里的 2D 像素风学习陪伴小应用。默认收起时在刘海左端探出小脑袋，鼠标悬停即可向下展开横向小房间，陪你专注、管理待办与系统日历，并按时提醒喝水与活动。

## 核心特性

- **原生 macOS 刘海交互**：基于 AppKit 无焦点浮窗（`NSPanel`）实现，支持物理刘海与无刘海虚拟刘海，提供紧凑 / 标准（`560 × 236 pt`）/ 宽敞三档展开尺寸与深色刘海、小屋同色两套主题。
- **程序化 2D 骨骼动画**：以单张原画素材配合 CoreGraphics 实时渲染，保证四肢定长不变形与零打滑步态：
  - 点击饮水机或定时喝水提醒：下椅 → 走去接水喝两口 → 跳回落座。
  - 点击哑铃架或定时运动提醒：下椅 → 面朝哑铃架取双哑铃 → 正面站姿哑铃飞鸟（侧平举 × 2，含力学缓动、顶峰受力微颤、疲劳表情、滑落汗珠与头旁气泡）→ 放回走回落座。
- **提醒后的「惊鸿一瞥」互动闭环**：定时喝水或运动播完回座后，奶蛙侧目斜瞥并弹出可点击确认气泡（`喝过水了嘛` / `运动好了嘛`），未点击确认前锁定刘海不自动缩小，点击确认后淡出、重置下一轮计时并恢复悬停收起。
- **专注时长（Focus Timer）**：支持逐分钟丝滑圆环调时、快捷预设、心流超时正计时、轻度绑定今日待办，收起态在刘海右翼以正圆进度环展示剩余时间。
- **To-Do List + macOS 日历双向同步**：左侧今日计划（本地持久化 + 从左到右划线动效），右侧通过原生 `EventKit` 与系统「日历」双向同步并支持窗口内直接新建日程。
- **事件提醒**：内置喝水与运动定时提醒，支持 1–240 分钟逐分钟调节与立即试播。

## 本地构建与运行

需要 macOS 13.0+ 与 Xcode Command Line Tools：

```bash
chmod +x build-app.sh
./build-app.sh
open build/奶蛙.app
```

## 目录结构

```text
├── App/                     # 窗口控制、视图页面、房间与奶蛙实时绘制
│   ├── FrogPainter.swift    # CoreGraphics 程序化角色/道具/气泡绘制
│   ├── RoomCanvas.swift     # 小房间画布、启动抠件、点击热区与惊鸿一瞥确认
│   ├── NotchController.swift
│   ├── NotchContainerView.swift
│   ├── FocusView.swift
│   ├── TodoView.swift
│   ├── RemindersView.swift
│   └── SettingsView.swift
├── Core/                    # 布局、主题、计时器、待办、日历与动作运动学
│   ├── WaterBreak.swift     # 喝水动作运动学
│   ├── DumbbellFly.swift    # 站姿哑铃飞鸟动作运动学
│   ├── FocusTimer.swift
│   ├── TodoStore.swift
│   ├── CalendarBridge.swift
│   └── ReminderManager.swift
├── Art/                     # 场景原画、角色参考与产品概念稿
├── build-app.sh             # 一键编译打包脚本
├── 产品想法.md               # 详细产品设计与演进记录
└── THIRD_PARTY_NOTICES.md   # 第三方参考与许可说明
```

## 第三方致谢

面板尺寸与刘海轮廓参考见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
