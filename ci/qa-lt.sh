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
log "=== fresh install 0.2.12, up to date"
adb uninstall $PK >/dev/null 2>&1; adb install -r cur/app-x86_64-debug.apk 2>&1 | tee -a $R; grant
log "$(adb shell dumpsys package $PK | grep versionName | tr -d '\r')"
adb logcat -c
open_check; shot latest
has "You are on the latest version" && log "PASS body: You are on the latest version" || log "FAIL latest body"
grep -q 'text="Check for updates"' /tmp/u.xml && log "PASS title Check for updates" || log "FAIL title"
grep -q 'newest version\|0.2.1' /tmp/u.xml && log "FAIL version number shown" || log "PASS no version number"
grep -q 'text="Close"' /tmp/u.xml && log "PASS Close button" || log "FAIL Close button"
tap "Close"
log "=== upgrade: 0.0.1 build over, then update available"
adb install -r old1/app-x86_64-debug.apk 2>&1 | tee -a $R; grant
log "$(adb shell dumpsys package $PK | grep versionName | tr -d '\r')"
open_check; shot available
has "A new version is available" && log "PASS body: A new version is available" || log "FAIL available body"
grep -q 'text="Download"' /tmp/u.xml && grep -q 'text="Close"' /tmp/u.xml && log "PASS buttons Download + Close" || log "FAIL buttons"
tap "Download"; sleep 1; shot downloading
if has "Downloading update"; then log "PASS downloading text"; grep -q 'text="Cancel"' /tmp/u.xml && log "PASS Cancel button" || log "FAIL no Cancel"; tap "Cancel"; sleep 2; log "cancel tapped"; shot after-cancel; else log "NOTE download finished before the downloading dialog could be read"; fi
sleep 20; shot after-download
dump; grep -o 'text="[^"]*"' /tmp/u.xml | grep -v 'text=""' | head -12 | tee -a $R
adb logcat -d > out/logcat.txt
grep -q "FATAL EXCEPTION" out/logcat.txt && log "FATAL" || log "NO FATAL"
