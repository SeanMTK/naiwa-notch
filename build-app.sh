#!/bin/bash
set -euo pipefail

project_dir="$(cd -- "$(dirname -- "$0")" && pwd -P)"
build_dir="$project_dir/build"
app_dir="$build_dir/奶蛙.app"
mkdir -p "$build_dir"
staging_dir="$(mktemp -d "$build_dir/.staging.XXXXXX")"
trap 'rm -rf -- "$staging_dir"' EXIT
contents="$staging_dir/奶蛙.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"

case "${1:-}" in
  --universal) architectures=(arm64 x86_64) ;;
  "") architectures=("$(uname -m)") ;;
  *) printf 'Usage: %s [--universal]\n' "$0" >&2; exit 2 ;;
esac

adapter="$project_dir/Vendor/MediaRemoteAdapter"
framework="$contents/Frameworks/MediaRemoteAdapter.framework"
mkdir -p "$framework/Versions/A/Resources"
ln -s A "$framework/Versions/Current"
ln -s Versions/Current/Resources "$framework/Resources"
ln -s Versions/Current/MediaRemoteAdapter "$framework/MediaRemoteAdapter"
cp "$adapter/Info.plist" "$framework/Versions/A/Resources/"
cp "$adapter/bin/mediaremote-adapter.pl" "$contents/Resources/"
bash "$project_dir/Scripts/sparkle.sh"
ditto "$build_dir/sparkle/Sparkle.framework" "$contents/Frameworks/Sparkle.framework"
cp "$build_dir/sparkle/LICENSE" "$contents/Resources/Sparkle-LICENSE.txt"
app_slices=()
adapter_slices=()
for arch in "${architectures[@]}"; do
  case "$arch" in
    arm64|x86_64) target="$arch-apple-macos13.0" ;;
    *) printf 'Unsupported Mac architecture: %s\n' "$arch" >&2; exit 1 ;;
  esac
  slice_dir="$staging_dir/$arch"
  mkdir -p "$slice_dir"
  xcrun clang -target "$target" -O2 -dynamiclib -fobjc-arc -I"$adapter/include" -I"$adapter/src" \
      -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
      -install_name @rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter \
      "$adapter"/src/{adapter,private,utility}/*.m -o "$slice_dir/MediaRemoteAdapter"

  xcrun swiftc -target "$target" -O -module-cache-path "$build_dir/ModuleCache" \
    -F "$build_dir/sparkle" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks -framework AppKit -framework Carbon -framework IOKit -framework UserNotifications -framework EventKit -framework QuartzCore \
    "$project_dir/Core/AppLanguage.swift" \
    "$project_dir/Core/AppTheme.swift" \
    "$project_dir/Core/IdleMonitor.swift" \
    "$project_dir/Core/BreakoutShow.swift" \
    "$project_dir/Core/NotchLayout.swift" \
    "$project_dir/Core/DismissShortcut.swift" \
    "$project_dir/Core/FreeRoam.swift" \
    "$project_dir/Core/WaterBreak.swift" \
    "$project_dir/Core/DumbbellFly.swift" \
    "$project_dir/Core/BedtimeSleep.swift" \
    "$project_dir/Core/SleepSchedule.swift" \
    "$project_dir/Core/FocusTimer.swift" \
    "$project_dir/Core/FocusCelebration.swift" \
    "$project_dir/Core/TodoStore.swift" \
    "$project_dir/Core/CalendarBridge.swift" \
    "$project_dir/Core/AgendaScheduler.swift" \
    "$project_dir/Core/WeatherService.swift" \
    "$project_dir/Core/RainAmbience.swift" \
    "$project_dir/Core/MusicController.swift" \
    "$project_dir/Core/ReminderManager.swift" \
    "$project_dir/App/NotchUIKit.swift" \
    "$project_dir/App/FrogPainter.swift" \
    "$project_dir/App/RoomDecor.swift" \
    "$project_dir/App/MilanoRoom.swift" \
    "$project_dir/App/WindowPainter.swift" \
    "$project_dir/App/RoomCanvas.swift" \
    "$project_dir/App/FocusView.swift" \
    "$project_dir/App/AgendaViews.swift" \
    "$project_dir/App/WeatherViews.swift" \
    "$project_dir/App/MusicView.swift" \
    "$project_dir/App/CalendarPickers.swift" \
    "$project_dir/App/TodoView.swift" \
    "$project_dir/App/RemindersView.swift" \
    "$project_dir/App/IdleSettingsView.swift" \
    "$project_dir/App/BreakoutPainter.swift" \
    "$project_dir/App/KnockSound.swift" \
    "$project_dir/App/StageOverlayPanel.swift" \
    "$project_dir/App/FloatingHeadPanel.swift" \
    "$project_dir/App/SettingsView.swift" \
    "$project_dir/App/NotchContainerView.swift" \
    "$project_dir/App/NotchController.swift" \
    "$project_dir/App/NaifrogApp.swift" \
    -o "$slice_dir/Naifrog"
  app_slices+=("$slice_dir/Naifrog")
  adapter_slices+=("$slice_dir/MediaRemoteAdapter")
done

if [[ "${#app_slices[@]}" -eq 1 ]]; then
  cp "${app_slices[0]}" "$contents/MacOS/Naifrog"
  cp "${adapter_slices[0]}" "$framework/Versions/A/MediaRemoteAdapter"
else
  xcrun lipo -create "${app_slices[@]}" -output "$contents/MacOS/Naifrog"
  xcrun lipo -create "${adapter_slices[@]}" -output "$framework/Versions/A/MediaRemoteAdapter"
fi
codesign --force --sign - "$framework"

cp "$project_dir/App/Info.plist" "$contents/Info.plist"
cp -R "$project_dir/Resources/en.lproj" "$project_dir/Resources/zh-Hans.lproj" "$contents/Resources/"
cp "$project_dir/Resources/AppIcon.icns" "$contents/Resources/AppIcon.icns"
cp "$project_dir/THIRD_PARTY_NOTICES.md" "$contents/Resources/"
cp "$project_dir/Art/Scenes/奶蛙小房间-双状态概念稿.png" "$contents/Resources/StudyRoom.png"
cp "$project_dir/Art/Characters/naifrog/references/奶蛙-低像素角色小样.png" "$contents/Resources/Frog.png"
headset="$project_dir/Resources/Characters/naifrog/MusicHead.png"
if [[ -f "$headset" ]]; then cp "$headset" "$contents/Resources/"; fi
codesign --force --sign - "$staging_dir/奶蛙.app"

rm -rf -- "$app_dir"
mv "$staging_dir/奶蛙.app" "$app_dir"
printf '%s\n' "$app_dir"
