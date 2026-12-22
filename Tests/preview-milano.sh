#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
sources=()
for file in App/*.swift; do
    if [[ "$file" != "App/NaifrogApp.swift" ]]; then sources+=("$file"); fi
done
xcrun swiftc -module-cache-path build/ModuleCache Core/*.swift "${sources[@]}" Tests/MilanoPreview.swift -o build/MilanoPreview
build/MilanoPreview
