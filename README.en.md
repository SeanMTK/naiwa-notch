# Naifrog

[简体中文](README.md) · **English**

Naifrog is a pixel-art companion that lives in your Mac's notch. Hover over its head to open a tiny room where you can start a focus session, check your tasks, or send the frog over to the water cooler. Macs without a physical notch get a virtual one.

## Download for Mac

**[Download for Mac (DMG)](https://github.com/xuyanggao81-gif/naiwa-notch/releases/latest/download/Naifrog-universal.dmg)** · [Release notes](https://github.com/xuyanggao81-gif/naiwa-notch/releases/latest)

Requires macOS 13 or later. The universal installer supports Apple Silicon and Intel Macs and includes Simplified Chinese and English. Open the DMG and drag Naifrog (奶蛙) into Applications. To switch languages, use **Settings → General → Language** and restart the app.

This public beta has yet to be notarized by Apple. If macOS cannot verify the developer on first launch, see [Apple’s instructions](https://support.apple.com/guide/mac-help/mh40616/mac).

**Upgrading from v0.2.0?** Quit Naifrog and replace the old copy in Applications once. Starting with v0.2.1, Settings → Updates lets you check for releases, turn off automatic checks or view release history.

## Windows

**[Download for Windows 10 (2004+) / 11 x64 (EXE)](https://github.com/xuyanggao81-gif/naiwa-notch/releases/latest/download/Naifrog-Windows-x64.exe)**

The room opens at the top of your main display when installation finishes. Double-click **奶蛙 Naifrog** on the desktop or choose **Naifrog** in Start to reopen it, even when the app is already running.

Click the middle of the top bar to collapse the room. It hides completely by default. Hover at the top center of the primary display for 0.2 seconds or click the tray icon to reopen it. Choose **Settings → General → Top Head** to keep a draggable frog visible.

- **Reminders and focus** · Select the bell to enable water or exercise reminders. Drag the ring, use the wheel or pick a preset. Click the speech bubble after a scheduled reminder or preview. Click the desk to link a task, start focus or enable overtime.
- **Tasks and calendar** · Enter HH:mm for a task alert. Create events with + and export .ics files. Connecting classic Outlook reads eight days of events from the default calendar every five minutes. Only “Save to Outlook” writes to it. Disconnecting removes the cached entries.
- **Room** · Click the frog to leave the chair. Water, exercise and idle reminders restart on return. Click the bed to sleep or wake up. Select a city under Weather for Open-Meteo forecasts. Search text and the chosen coordinates are sent to Open-Meteo. Rain sound is optional. The music button controls Windows media sessions.
- **Upgrade** · Use Check for Updates in the tray menu or quit and run the new installer. Tasks and preferences stay on the device.

Windows may warn about an unknown publisher because this installer lacks an Authenticode signature.

Both apps check GitHub Pages automatically by default and ask before installing updates. They verify signed feeds and packages. First-time downloads can be checked against SHA256SUMS on the release page. See the [release guide](docs/RELEASING.md) for the build workflow. The trailer and feature guide below show the Mac edition.

## Watch the 48-second trailer

https://github.com/user-attachments/assets/276bbe92-34e5-4ce5-8602-f472ebc19269

[Download the original MP4](https://raw.githubusercontent.com/xuyanggao81-gif/naiwa-notch/main/docs/media/naifrog-trailer.mp4)

See Naifrog tap the glass, take a sip and glance back at you, cross off a task, celebrate a focus session, and tuck itself into bed in the dark room. Turn on the sound for the original score and the two knocks.

## Build from Source

Build from source on **macOS 13 or later**, on either Apple Silicon or Intel. Install the Xcode Command Line Tools, then run:

```bash
git clone https://github.com/xuyanggao81-gif/naiwa-notch.git
cd naiwa-notch
./build-app.sh
open build/奶蛙.app
```

Hover over the frog at the top of your screen to open the room. Use the gear or the frog icon in the macOS menu bar to open settings. To switch the interface to English, choose **English** under **设置 → 通用与外观 → 语言** (**Settings → General → Language**) and restart Naifrog. Your language preference is saved. macOS permission prompts use the system language.

| Try | Where to find it |
| --- | --- |
| Water and exercise breaks | Click the water cooler or dumbbell rack. Use the bell tab to schedule reminders. |
| Focus and celebration | Click the desk to start a timer. Select **Preview Focus Celebration** in the menu bar to preview the celebration. |
| Idle reminder | Open **Routine** in Settings and click **Preview** to see the frog tap the screen. |
| The dark room | In **General**, select **Dark Milano**. |
| Tasks and calendar | Open the to-do tab. Grant Calendar access if you want to use system events. |
| Music and weather | Click the music note for playback controls. Select a city in Settings, then click the room's window for the forecast. |

## A room with routines

- **Three room sizes and two themes.** Choose compact, standard, or wide. The dark Milano room uses walnut, leather, stone, and brass, with an animated city view. Select **Light Wood** to return to the light wood room.
- **Water and exercise reminders.** Set each interval from 1 to 240 minutes. After a scheduled animation, the frog looks back and asks whether you took a break. Click the confirmation bubble to start the next interval.
- **Sleep schedule.** Optional automatic bedtime starts with a 22:00–08:00 window. Water and exercise reminders pause during sleep. A due task, calendar event, or focus celebration can temporarily wake the frog. Click it in bed to keep it awake until the next bedtime.
- **Idle reminder.** This optional reminder runs independently of the focus timer. Set an idle threshold from 1 to 1,440 minutes. When it fires, the frog leaves its room and knocks twice. Click the frog, move the pointer for about half a second, or press Esc to send it back. Settings include a quiet period, full-screen protection, and a mute switch for the knocks. Idle detection uses the time since input and does not record what you type.

## Focus, tasks, and Calendar

- Set a timer with presets or the dial and optionally link it to a task. The ring on the right side of the collapsed notch shows remaining time. You can take a five-minute break or let the timer count up past the target in flow mode.
- Finish a focus session and Naifrog celebrates with nine jumping jacks. The menu bar preview plays the animation without adding a focus record.
- Add due times to local tasks and carry unfinished items forward. A tiny frog draws the strike-through when you complete a task. With macOS Reduce Motion enabled, the completion state remains visible with reduced animation.
- With Calendar permission, view and create events in writable macOS calendars through EventKit. Choose which calendars trigger reminders and adjust the default lead times of one day, one hour, and thirty minutes. Naifrog schedules these reminders while it is running.

## Music and the window view

- **Apple Music.** Play, pause, skip, seek, shuffle, and change repeat mode from the notch. macOS may prompt for Automation permission the first time Naifrog controls Music.
- **NetEase Cloud Music and QQ Music.** Playback information comes from the bundled MediaRemote Adapter. Available controls depend on what the player exposes. This integration uses a private macOS API, so behavior may vary across macOS versions. [MediaRemote Adapter](https://github.com/ungive/mediaremote-adapter/tree/v0.9.1)
- **Now playing.** When the notch is collapsed during playback, a rotating frog wearing headphones appears beside the focus ring. The waveform is animated and does not use microphone input.
- **Weather.** Select a city manually to see its temperature and hourly forecast. The room window follows the city's weather and daylight, with manual scene overrides. City search and forecasts use Open-Meteo, and no location permission is required. [Open-Meteo](https://open-meteo.com/)

## Develop and test

```bash
./Tests/run-tests.sh
./Tests/preview-milano.sh
```

The tests use isolated data and can run offline. The Milano preview renders room sizes, lighting, weather, and character poses to `build/`.

| Path | What lives there |
| --- | --- |
| [App](App/) | AppKit panels, views, and Core Graphics rendering |
| [Core](Core/) | Timers, reminders, integrations, and animation timing |
| [Art](Art/) | Room artwork, character references, and mockups |
| [Tests](Tests/) | Automated tests and room previews |
| [Promo](Promo/) | Trailer renderer, original score, and export instructions |

See the Chinese [product design notes](产品想法.md) for feature decisions and [third-party notices](THIRD_PARTY_NOTICES.md) for credits and dependency licenses.
