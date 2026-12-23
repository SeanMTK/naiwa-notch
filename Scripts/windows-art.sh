#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
views=()
for f in App/*.swift; do
  if [[ "$f" != App/NaifrogApp.swift ]]; then views+=("$f"); fi
done
xcrun swiftc -O -D WINDOWS_ART -module-cache-path build/ModuleCache Core/*.swift "${views[@]}" Scripts/WindowsArt.swift Scripts/WindowsControls.swift -o build/WindowsArt
build/WindowsArt -naifrogLanguage en
build/WindowsArt -naifrogLanguage zh-Hans
