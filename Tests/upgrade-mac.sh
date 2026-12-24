#!/bin/bash
set -euxo pipefail
[[ "$GITHUB_ACTIONS" == true ]]
cd "$RUNNER_TEMP"
curl -fsSL --retry 3 https://github.com/xuyanggao81-gif/naiwa-notch/releases/download/v0.2.3/Naifrog-universal.dmg -o old.dmg
echo '0f7fb77961ee4624b6452fca764725ba6e04cef9c54ceca3a27c2e5461cca17f  old.dmg' | shasum -a256 -c -
mkdir mnt
hdiutil attach -readonly -nobrowse -mountpoint "$PWD/mnt" old.dmg
app="$HOME/Applications/奶蛙.app"
mkdir -p "$HOME/Applications"
ditto mnt/奶蛙.app "$app"
hdiutil detach "$PWD/mnt"
frameworks="$app/Contents/Frameworks"
mkdir -p Check.app/Contents/{MacOS,Frameworks}
ditto "$frameworks/Sparkle.framework" Check.app/Contents/Frameworks/Sparkle.framework
cp "$app/Contents/Info.plist" Check.app/Contents/Info.plist
plutil -replace CFBundleIdentifier -string local.naifrog.upgradecheck Check.app/Contents/Info.plist
plutil -replace CFBundleExecutable -string Check Check.app/Contents/Info.plist
clang -fblocks -F "$frameworks" -framework AppKit -framework Sparkle -Wl,-rpath,@executable_path/../Frameworks "$GITHUB_WORKSPACE/Tests/UpgradeMac.m" -o Check.app/Contents/MacOS/Check
codesign -s - -f Check.app
defaults write local.naifrog.room naifrogLanguage en
defaults write local.naifrog.room appTheme darkNotch
defaults write local.naifrog.room SUEnableAutomaticChecks -bool false
data="$HOME/Library/Application Support/Naifrog"
mkdir -p "$data"
echo '[{"id":"26A824C3-50A4-4A28-AF09-9E2AC75FD978","title":"Upgrade fixture","isCompleted":false,"createdAt":800000000,"dayKey":"2026-12-22"}]' > "$data/todos.json"
open "$app"
sleep 5
ps -axo pid,comm | grep -i Naifrog || true
old=$(pgrep -f "/Contents/MacOS/Naifrog" | head -1)
echo "Old process $old"
Check.app/Contents/MacOS/Check "$app" &
probe=$!
for i in {1..120}; do
  if [[ "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist" || true)" == "0.2.4" ]]; then break; fi
  if ! kill -0 "$probe" 2>/dev/null; then wait "$probe"; break; fi
  sleep 1
done
sleep 8
[[ "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" == "0.2.4" ]]
codesign --verify --deep --strict "$app"
new=$(pgrep -f "/Contents/MacOS/Naifrog" | head -1)
[[ "$old" != "$new" ]]
grep -q 'Upgrade fixture' "$data/todos.json"
[[ "$(defaults read local.naifrog.room naifrogLanguage)" == en ]]
[[ "$(defaults read local.naifrog.room appTheme)" == darkNotch ]]
echo "PASS Sparkle 0.2.3 -> 0.2.4, relaunched $old -> $new, tasks, theme and language preserved"
