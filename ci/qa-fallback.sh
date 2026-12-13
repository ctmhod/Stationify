#!/usr/bin/env bash
mkdir -p out; R=out/report.txt; : > $R
PK=com.ctmhod.stationify
log(){ echo "$*" | tee -a $R; }
SZ=$(adb shell wm size | grep -o '[0-9]*x[0-9]*' | tail -1); W=${SZ%x*}; H=${SZ#*x}
log "API $(adb shell getprop ro.build.version.sdk | tr -d '\r') screen $SZ"
shot(){ adb exec-out screencap -p > out/$1.png; }
dump(){ for i in 1 2 3 4 5; do adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1 && adb pull /sdcard/u.xml /tmp/u.xml >/dev/null 2>&1 && [ -s /tmp/u.xml ] && return 0; sleep 3; done; return 1; }
has(){ dump; grep -q "text=\"$1" /tmp/u.xml; }
tap(){ dump; c=$(python3 - "$1" <<'PY'
import re,sys
l=sys.argv[1].lower(); x=open('/tmp/u.xml',encoding='utf-8',errors='ignore').read(); m=[]
for tag in re.findall(r'<node[^>]*>',x):
    b=re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"',tag)
    if not b: continue
    for a in ('text','content-desc'):
        t=re.search(a+r'="([^"]*)"',tag)
        if t and l in t.group(1).lower(): m.append((len(t.group(1)),(int(b.group(1))+int(b.group(3)))//2,(int(b.group(2))+int(b.group(4)))//2)); break
m.sort()
if m: print(m[0][1],m[0][2])
PY
); [ -n "$c" ] && adb shell input tap $c; }
open_check(){
  adb shell am force-stop $PK; adb shell monkey -p $PK -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; sleep 10
  tap "Settings"; sleep 4
  for i in $(seq 1 12); do has "Check for updates" && break; adb shell input swipe $((W/2)) $((H*3/4)) $((W/2)) $((H/4)) 400; sleep 2; done
  tap "Check for updates" || log "FAIL row not found"; sleep 9
}
grant(){ for p in ACCESS_FINE_LOCATION POST_NOTIFICATIONS; do adb shell pm grant $PK android.permission.$p >/dev/null 2>&1; done; }
log "=== failed update check offers the download page"
adb uninstall $PK >/dev/null 2>&1; adb install -r cur/app-x86_64-debug.apk 2>&1 | tee -a $R; grant
adb logcat -c
adb shell svc wifi disable; adb shell svc data disable; adb shell cmd connectivity airplane-mode enable >/dev/null 2>&1; sleep 4
open_check; sleep 6; shot failed-check
dump
grep -q 'text="Retry"' /tmp/u.xml && log "PASS failed check shows Retry" || log "FAIL no Retry button"
grep -q 'text="Open download page"' /tmp/u.xml && log "PASS dialog offers Open download page" || log "FAIL no Open download page button"
adb logcat -c
tap "Open download page"; sleep 5; shot after-open-page
adb logcat -d | grep -E "START u0|VIEW" | grep -i "ctmhod.github.io/Stationify" | head -3 > out/intent.txt
[ -s out/intent.txt ] && log "PASS the releases page was opened" || log "FAIL no VIEW intent for the releases page seen"
adb shell cmd connectivity airplane-mode disable >/dev/null 2>&1; adb shell svc wifi enable
adb logcat -d > out/logcat.txt
grep -q "FATAL EXCEPTION" out/logcat.txt && log "FATAL" || log "NO FATAL"

log "=== other update dialogs use the same buttons (posing as an older version)"
sleep 12
adb shell am force-stop $PK
adb shell am start -n $PK/com.ctmhod.stationify.MainActivity --es stationify_fake_version 0.0.1 >/dev/null 2>&1; sleep 10
tap "Settings"; sleep 4
for i in $(seq 1 12); do has "Check for updates" && break; adb shell input swipe $((W/2)) $((H*3/4)) $((W/2)) $((H/4)) 400; sleep 2; done
tap "Check for updates"; sleep 12
dump; shot state-available
grep -q 'text="Download"' /tmp/u.xml && log "PASS update available shows Download" || log "FAIL no Download button"
tap "Download"; sleep 2; dump; shot state-downloading
grep -q 'text="Cancel"' /tmp/u.xml && log "PASS downloading shows Cancel" || log "NOTE no Cancel (finished fast, or permission screen)"
sleep 20; dump; shot state-after-download
adb logcat -d > out/logcat2.txt
grep -q "FATAL EXCEPTION" out/logcat2.txt && log "FATAL 2" || log "NO FATAL 2"
