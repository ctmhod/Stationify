#!/usr/bin/env bash
# Stationify emulator QA: install, launcher icon, launch, search, play, screenshot each step.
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

adb install -r app/build/outputs/apk/debug/app-arm64-v8a-debug.apk

# launcher icon: home screen, then app drawer scrolled down to S
adb shell input keyevent KEYCODE_HOME
sleep 2
shot 00-home.png
adb shell input swipe 540 1600 540 500
sleep 2
adb shell input swipe 540 1600 540 500
sleep 2
shot 00-icon-drawer.png
adb shell input keyevent KEYCODE_HOME
sleep 1

adb shell am start -n com.ctmhod.stationify/.MainActivity
sleep 12
shot 01-launch.png

# tap the centered search box and type a query
adb shell input tap 540 960
sleep 2
adb shell input text "jazz"
sleep 8
# hide the keyboard so results are visible
adb shell input keyevent 4
sleep 2
shot 02-results.png

# tap the first search result -> should add + start playback
adb shell input tap 540 420
sleep 12
shot 03-playing.png

echo "QA done"
