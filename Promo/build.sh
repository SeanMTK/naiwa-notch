#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/promo ../奶蛙宣传片
sources=()
for file in App/*.swift; do
 case "$file" in
 App/NaifrogApp.swift) continue ;;
 App/TodoView.swift) sed 's/private final class TodoRowView/final class TodoRowView/' "$file" >build/promo/TodoView.swift ;;
 App/WindowPainter.swift) sed 's/private(set) var time:/var time:/' "$file" >build/promo/WindowPainter.swift ;;
 App/MusicView.swift) sed 's/CACurrentMediaTime()/filmTime/g' "$file" >build/promo/MusicView.swift ;;
 *) sources+=("$file");;
 esac
done
sed 's/let finish = Date().addingTimeInterval(remainingSeconds)/let finish = Calendar.current.date(bySettingHour:10, minute:30, second:0, of:Date())!/' Core/FocusTimer.swift >build/promo/FocusTimer.swift
for file in Core/*.swift; do
 if [[ "$file" != Core/FocusTimer.swift ]]; then sources+=("$file"); fi
done
xcrun swiftc -j 5 -module-cache-path build/ModuleCache "${sources[@]}" build/promo/*.swift Promo/*.swift -o build/promo/Film
