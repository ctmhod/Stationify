#!/usr/bin/env bash
# Stationify emulator QA: install, launcher icon, launch, search, play, screenshot each step.
# Content rule (user): no music in screenshots - search a Quran radio station only.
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

# tap the centered search box (locate it via UI dump, fallback to fixed coords)
coords=""
adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || true
adb pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1 || true
if [ -f /tmp/ui.xml ]; then
  coords=$(python3 - <<'PYEOF'
import re
xml = open('/tmp/ui.xml', encoding='utf-8', errors='ignore').read()
m = re.search(r'resource-id="com\.ctmhod\.stationify:id/search_box_card"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', xml)
if m:
    x = (int(m.group(1)) + int(m.group(3))) // 2
    y = (int(m.group(2)) + int(m.group(4))) // 2
    print(f"{x} {y}")
PYEOF
)
fi
if [ -n "$coords" ]; then
  echo "tapping search box at $coords"
  adb shell input tap $coords
else
  echo "search box not found in UI dump, tapping fallback coords"
  adb shell input tap 540 960
fi
sleep 2
adb shell input text "quran"
sleep 8
# hide the keyboard so results are visible
adb shell input keyevent 4
sleep 2
shot 02-results.png

# tap the first search result -> battery permission prompt should appear first
adb shell input tap 540 420
sleep 6
shot 03a-battery-prompt.png
# accept "let app run in background" so playback can start
coords=""
adb shell uiautomator dump /sdcard/ui2.xml >/dev/null 2>&1 || true
adb pull /sdcard/ui2.xml /tmp/ui2.xml >/dev/null 2>&1 || true
if [ -f /tmp/ui2.xml ]; then
  coords=$(python3 - <<'PYEOF'
import re
xml = open('/tmp/ui2.xml', encoding='utf-8', errors='ignore').read()
for label in ('Allow', 'ALLOW', 'allow'):
    for m in re.finditer(r'text="%s"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"' % label, xml):
        x = (int(m.group(1)) + int(m.group(3))) // 2
        y = (int(m.group(2)) + int(m.group(4))) // 2
        print(f"{x} {y}")
        raise SystemExit
PYEOF
)
fi
if [ -n "$coords" ]; then
  echo "accepting battery prompt at $coords"
  adb shell input tap $coords
fi
sleep 10
shot 03-playing.png

# === persistence test: force-stop, inspect storage, relaunch ===
echo "--- persistence: storage before force-stop ---"
adb shell ls -la /sdcard/Android/data/com.ctmhod.stationify/files/collection/ || true
adb shell cat /sdcard/Android/data/com.ctmhod.stationify/files/collection/collection.json | head -c 400 || true
adb shell am force-stop com.ctmhod.stationify
sleep 3
echo "--- persistence: storage after force-stop ---"
adb shell ls -la /sdcard/Android/data/com.ctmhod.stationify/files/collection/ || true
adb shell am start -n com.ctmhod.stationify/.MainActivity
sleep 10
shot 04-after-restart.png

# === station card tap: card has no play button now; tapping the card must start playback ===
adb shell uiautomator dump /sdcard/card.xml >/dev/null 2>&1 || true
adb pull /sdcard/card.xml /tmp/card.xml >/dev/null 2>&1 || true
cardxy=$(python3 - <<'PYEOF'
import re
xml = open('/tmp/card.xml', encoding='utf-8', errors='ignore').read()
m = re.search(r'resource-id="com\.ctmhod\.stationify:id/station_name"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', xml) or re.search(r'text="[^"]*Quran[^"]*"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', xml)
if m:
    print((int(m.group(1))+int(m.group(3)))//2, (int(m.group(2))+int(m.group(4)))//2)
PYEOF
)
echo "card tap at: $cardxy"
[ -n "$cardxy" ] && adb shell input tap $cardxy
sleep 8
shot 04b-card-tapped.png

# === rotation test ===
adb shell settings put system accelerometer_rotation 0
adb shell settings put system user_rotation 1
sleep 4
shot 05-rotated.png
adb shell settings put system user_rotation 0
adb shell settings put system accelerometer_rotation 1
sleep 3

# === bad stream URL test ===
adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || true
adb pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1 || true
coords=$(python3 - <<'PYEOF'
import re
xml = open('/tmp/ui.xml', encoding='utf-8', errors='ignore').read()
m = re.search(r'resource-id="com\.ctmhod\.stationify:id/search_box_card"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', xml)
if m:
    print((int(m.group(1))+int(m.group(3)))//2, (int(m.group(2))+int(m.group(4)))//2)
PYEOF
)
[ -n "$coords" ] && adb shell input tap $coords
sleep 2
adb shell input text "http://example.invalid/nostream"
sleep 2
adb shell input keyevent 66
sleep 8
shot 06-bad-url.png

# === offline test ===
adb shell svc wifi disable || true
adb shell svc data disable || true
sleep 2
coords=$(python3 - <<'PYEOF'
import re, subprocess
subprocess.run(['adb','shell','uiautomator','dump','/sdcard/ui.xml'], capture_output=True)
subprocess.run(['adb','pull','/sdcard/ui.xml','/tmp/ui.xml'], capture_output=True)
xml = open('/tmp/ui.xml', encoding='utf-8', errors='ignore').read()
m = re.search(r'resource-id="com\.ctmhod\.stationify:id/search_box_card"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', xml)
if m:
    print((int(m.group(1))+int(m.group(3)))//2, (int(m.group(2))+int(m.group(4)))//2)
PYEOF
)
[ -n "$coords" ] && adb shell input tap $coords
sleep 2
adb shell input text "quran"
sleep 8
shot 07-offline-search.png
adb shell svc wifi enable || true
adb shell svc data enable || true
sleep 6

# === settings screen shot ===
adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || true
adb pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1 || true
coords=$(python3 - <<'PYEOF'
import re
xml = open('/tmp/ui.xml', encoding='utf-8', errors='ignore').read()
for pat in (r'content-desc="Settings"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', r'resource-id="com\.ctmhod\.stationify:id/settings_button"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"'):
    m = re.search(pat, xml)
    if m:
        print((int(m.group(1))+int(m.group(3)))//2, (int(m.group(2))+int(m.group(4)))//2)
        break
PYEOF
)
[ -n "$coords" ] && adb shell input tap $coords
sleep 4
shot 08-settings.png
adb shell input swipe 540 1500 540 400 400
sleep 2
adb shell input swipe 540 1500 540 400 400
sleep 2
shot 08b-settings-bottom.png
adb shell input keyevent KEYCODE_BACK
sleep 2

echo "QA done"
