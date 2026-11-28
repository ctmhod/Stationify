#!/usr/bin/env bash
# Arabic-locale persistence QA: set ar-EG, add a station, force-stop, relaunch, verify it is still there.
set -e
shot() { mkdir -p shots; adb shell screencap -p /sdcard/shot.png && adb pull /sdcard/shot.png "shots/$1" >/dev/null; echo "saved shots/$1"; }

adb root || true
sleep 3
adb wait-for-device
adb shell setprop persist.sys.locale ar-EG
adb shell setprop ctl.restart zygote
adb wait-for-device
for i in $(seq 1 60); do
  if [ "$(adb shell getprop sys.boot_completed | tr -d '\r')" = "1" ]; then break; fi
  sleep 5
done
sleep 8
adb shell am start -n com.ctmhod.stationify/.MainActivity
sleep 10
shot 15-arabic-launch.png

# search + add + play a quran station (same flow as the main QA)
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
adb shell input text "quran"
sleep 10
adb shell input tap 540 420
sleep 6
# accept battery prompt if shown
adb shell uiautomator dump /sdcard/ui2.xml >/dev/null 2>&1 || true
adb pull /sdcard/ui2.xml /tmp/ui2.xml >/dev/null 2>&1 || true
coords=$(python3 - <<'PYEOF'
import re
xml = open('/tmp/ui2.xml', encoding='utf-8', errors='ignore').read()
for label in ('Allow', 'ALLOW', '\u0633\u0645\u0627\u062d', '\u0627\u0644\u0633\u0645\u0627\u062d'):
    for m in re.finditer(r'text="([^"]*%s[^"]*)"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"' % label, xml):
        print((int(m.group(2))+int(m.group(4)))//2, (int(m.group(3))+int(m.group(5)))//2)
        raise SystemExit
PYEOF
)
[ -n "$coords" ] && adb shell input tap $coords
sleep 10
shot 16-arabic-playing.png
echo "--- arabic: collection file ---"
adb shell cat /sdcard/Android/data/com.ctmhod.stationify/files/collection/collection.json | head -c 300 || true

adb shell am force-stop com.ctmhod.stationify
sleep 3
adb shell am start -n com.ctmhod.stationify/.MainActivity
sleep 10
shot 17-arabic-after-restart.png
echo "--- arabic: collection file after restart ---"
adb shell ls -la /sdcard/Android/data/com.ctmhod.stationify/files/collection/ || true

# restore English
adb shell setprop persist.sys.locale en-US
adb shell setprop ctl.restart zygote
adb wait-for-device
for i in $(seq 1 60); do
  if [ "$(adb shell getprop sys.boot_completed | tr -d '\r')" = "1" ]; then break; fi
  sleep 5
done
echo "locale QA done"
