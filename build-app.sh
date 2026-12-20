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

case "$(uname -m)" in
  arm64) target=arm64-apple-macos13.0 ;;
  x86_64) target=x86_64-apple-macos13.0 ;;
  *) printf 'Unsupported Mac architecture.\n' >&2; exit 1 ;;
esac

xcrun swiftc -target "$target" -O -module-cache-path "$build_dir/ModuleCache" \
  -framework AppKit -framework EventKit -framework QuartzCore \
  "$project_dir/Core/AppTheme.swift" \
  "$project_dir/Core/NotchLayout.swift" \
  "$project_dir/Core/WaterBreak.swift" \
  "$project_dir/Core/DumbbellFly.swift" \
  "$project_dir/Core/BedtimeSleep.swift" \
  "$project_dir/Core/FocusTimer.swift" \
  "$project_dir/Core/TodoStore.swift" \
  "$project_dir/Core/CalendarBridge.swift" \
  "$project_dir/Core/ReminderManager.swift" \
  "$project_dir/App/NotchUIKit.swift" \
  "$project_dir/App/FrogPainter.swift" \
  "$project_dir/App/RoomDecor.swift" \
  "$project_dir/App/RoomCanvas.swift" \
  "$project_dir/App/FocusView.swift" \
  "$project_dir/App/CalendarPickers.swift" \
  "$project_dir/App/TodoView.swift" \
  "$project_dir/App/RemindersView.swift" \
  "$project_dir/App/SettingsView.swift" \
  "$project_dir/App/NotchContainerView.swift" \
  "$project_dir/App/NotchController.swift" \
  "$project_dir/App/NaifrogApp.swift" \
  -o "$contents/MacOS/Naifrog"

cp "$project_dir/App/Info.plist" "$contents/Info.plist"
cp "$project_dir/THIRD_PARTY_NOTICES.md" "$contents/Resources/"
cp "$project_dir/Art/Scenes/奶蛙小房间-双状态概念稿.png" "$contents/Resources/StudyRoom.png"
cp "$project_dir/Art/Characters/naifrog/references/奶蛙-低像素角色小样.png" "$contents/Resources/Frog.png"
codesign --force --sign - "$staging_dir/奶蛙.app"

rm -rf -- "$app_dir"
mv "$staging_dir/奶蛙.app" "$app_dir"
printf '%s\n' "$app_dir"
