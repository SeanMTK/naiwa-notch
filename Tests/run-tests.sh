#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
for name in Companion Agenda Weather Music Idle Roam; do
    xcrun swiftc -module-cache-path build/ModuleCache Core/*.swift "Tests/${name}Tests.swift" -o "build/${name}Tests"
    "build/${name}Tests"
done
xcrun swiftc -module-cache-path build/ModuleCache Core/{AppLanguage,AppTheme,NotchLayout,MusicController}.swift \
    App/{NotchUIKit,MusicView}.swift Tests/MusicViewTests.swift -o build/MusicViewTests
build/MusicViewTests
xcrun swiftc -module-cache-path build/ModuleCache Core/{AppLanguage,IdleMonitor,BreakoutShow,NotchLayout,WaterBreak,AppTheme}.swift \
    App/{NotchUIKit,BreakoutPainter,KnockSound,StageOverlayPanel}.swift Tests/BreakoutTests.swift -o build/BreakoutTests
build/BreakoutTests
views=()
for file in App/*.swift; do
    if [[ "$file" != "App/NaifrogApp.swift" ]]; then views+=("$file"); fi
done
xcrun swiftc -module-cache-path build/ModuleCache Core/*.swift "${views[@]}" Tests/CompanionViewTests.swift -o build/CompanionViewTests
build/CompanionViewTests
build/CompanionViewTests -naifrogLanguage en --check-english
