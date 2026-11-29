#!/usr/bin/env bash
# Full app tour on the emulator. Tolerant: a missing control is logged and skipped.
mkdir -p tour
n=0
shot() { n=$((n+1)); f=$(printf "tour/%02d-%s.png" $n "$1"); adb shell screencap -p /sdcard/s.png && adb pull /sdcard/s.png "$f" >/dev/null; echo "SHOT $f"; labels; }
dump_ui() { rm -f /tmp/u.xml; for i in 1 2 3; do adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1 && adb pull /sdcard/u.xml /tmp/u.xml >/dev/null 2>&1 && [ -s /tmp/u.xml ] && return 0; sleep 3; done; return 1; }
labels() { dump_ui || return; python3 - <<'PY'
import re
x=open('/tmp/u.xml',encoding='utf-8',errors='ignore').read()
out=[]
for t in re.findall(r'<node[^>]*>',x):
    if 'clickable="true"' in t or 'checkable="true"' in t:
        a=[re.search(k+r'="([^"]*)"',t) for k in ('text','content-desc','resource-id')]
        s='|'.join(m.group(1).replace('com.ctmhod.stationify:id/','') for m in a if m and m.group(1))
        if s: out.append(s)
print('  CLICKABLE: '+' ; '.join(out[:30]))
PY
}
find_xy() { python3 - "$1" <<'PY'
import re,sys
l=sys.argv[1].lower(); x=open('/tmp/u.xml',encoding='utf-8',errors='ignore').read(); m=[]
for t in re.findall(r'<node[^>]*>',x):
    b=re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"',t)
    if not b: continue
    hit=[mm.group(1) for k in ('text','content-desc','resource-id') for mm in [re.search(k+r'="([^"]*)"',t)] if mm and l in mm.group(1).lower()]
    if hit:
        c='clickable="true"' in t
        m.append((0 if c else 1,len(min(hit,key=len)),(int(b.group(1))+int(b.group(3)))//2,(int(b.group(2))+int(b.group(4)))//2))
if m:
    m.sort(); print(m[0][2],m[0][3])
PY
}
tap() { dump_ui || true; xy=$(find_xy "$1"); echo "TAP '$1' -> ${xy:-NOT FOUND}"; [ -n "$xy" ] && adb shell input tap $xy; sleep ${2:-3}; [ -n "$xy" ]; }
longtap() { dump_ui || true; xy=$(find_xy "$1"); echo "LONGTAP '$1' -> ${xy:-NOT FOUND}"; [ -n "$xy" ] && adb shell input swipe $xy $xy 1200; sleep ${2:-3}; [ -n "$xy" ]; }
taps() { scrollup; scrollup; scrollup; xy=; for k in 1 2 3 4 5 6; do dump_ui || true; xy=$(find_xy "$1"); [ -n "$xy" ] && break; scrolldown; done; echo "TAPS '$1' -> ${xy:-NOT FOUND}"; [ -n "$xy" ] && adb shell input tap $xy; sleep ${2:-3}; [ -n "$xy" ]; }
back() { adb shell input keyevent 4; sleep 2; }
scrolldown() { adb shell input swipe 540 1500 540 600 400; sleep 2; }
scrollup() { adb shell input swipe 540 600 540 1500 400; sleep 2; }
relaunch() { adb shell am force-stop com.ctmhod.stationify; sleep 2; adb shell am start -n com.ctmhod.stationify/.MainActivity >/dev/null; sleep 9; }

adb wait-for-device
for i in $(seq 1 60); do [ "$(adb shell getprop sys.boot_completed | tr -d '\r')" = 1 ] && break; sleep 5; done
sleep 8
adb shell input keyevent 82 || true
adb install -r "$1"
adb shell pm grant com.ctmhod.stationify android.permission.POST_NOTIFICATIONS 2>/dev/null || true
adb shell cmd uimode night no
relaunch
adb logcat -d -b crash | head -40 > tour/crash.txt; cat tour/crash.txt
shot start-light
tap suggestion_chip_quran 8; shot after-chip-quran
tap station_name 6; shot after-pick-station
tap "Allow" 8; shot after-station-playing
adb shell input keyevent 4; sleep 2; shot after-back
relaunch
adb shell settings put system accelerometer_rotation 0; adb shell settings put system user_rotation 1; sleep 3
shot start-landscape
adb shell settings put system user_rotation 0; sleep 2
adb shell pm clear com.ctmhod.stationify; adb shell cmd uimode night yes; sleep 3
relaunch
shot start-dark
adb shell wm size 720x1280; adb shell wm density 320; sleep 3; adb shell pm clear com.ctmhod.stationify; relaunch
shot start-small-screen
adb shell wm size reset; adb shell wm density reset
adb shell cmd uimode night no
adb shell svc wifi disable; adb shell svc data disable; sleep 3
adb shell pm clear com.ctmhod.stationify; relaunch; shot start-offline; tap suggestion_chip_news 8; shot chip-offline
adb shell svc wifi enable; adb shell svc data enable
sleep 5; adb shell cmd uimode night no; sleep 3; relaunch; sleep 3
tap settings_button 4; shot settings-top
scrolldown; scrolldown; scrolldown; scrolldown; shot settings-about
back; back
echo CHIPS DONE
