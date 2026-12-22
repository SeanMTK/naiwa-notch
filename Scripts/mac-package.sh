#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
./build-app.sh --universal
app=build/奶蛙.app
codesign --verify --deep --strict "$app"
for bin in MacOS/Naifrog Frameworks/Sparkle.framework/Sparkle Frameworks/MediaRemoteAdapter.framework/MediaRemoteAdapter; do
  lipo "$app/Contents/$bin" -verify_arch arm64 x86_64
done
mkdir -p build/dist
stage=$(mktemp -d build/dmg.XXXXXX)
ditto "$app" "$stage/奶蛙.app"
ln -s /Applications "$stage/Applications"
dmg=build/dist/Naifrog-universal.dmg
hdiutil create -ov -format UDZO -fs HFS+ -volname Naifrog -srcfolder "$stage" "$dmg"
hdiutil verify "$dmg"
