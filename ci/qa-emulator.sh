#!/usr/bin/env bash
# Stationify emulator QA: install, launch, search, play, screenshot each step.
set -euo pipefail

SHOTS=./shots
mkdir -p "$SHOTS"

shot() {
  adb shell screencap -p /sdcard/shot.png
  adb pull /sdcard/shot.png "$SHOTS/$1" >/dev/null
  echo "captured $1"
}

adb wait-for-device
adb shell input keyevent 82 || true

adb install -r app/build/outputs/apk/debug/app-debug.apk
adb shell am start -n com.ctmhod.stationify/.MainActivity
sleep 12
shot 01-launch.png

# focus the search box and type a query
adb shell input tap 540 150
sleep 2
adb shell input text "jazz"
sleep 8
# hide the keyboard so results are visible
adb shell input keyevent 4
sleep 2
shot 02-results.png

# tap the first search result -> should add + start playback
adb shell input tap 540 500
sleep 12
shot 03-playing.png

echo "QA done"
