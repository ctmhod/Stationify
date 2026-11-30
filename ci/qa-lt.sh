#!/usr/bin/env bash
# API 29 QA for the Check updates wording: fresh install + upgrade from 0.2.11, latest-version dialog, update-available dialog, cancel.
mkdir -p out; R=out/report.txt; : > $R
log(){ echo "$*" | tee -a $R; }
adb shell wm size 1080x1920; adb shell wm density 420
log "API $(adb shell getprop ro.build.version.sdk | tr -d '\r')"
adb install -r old/*x86_64.apk 2>&1 | tee -a $R
adb install -r cur/app-x86_64-debug.apk 2>&1 | tee -a $R
log "installed: $(adb shell dumpsys package com.ctmhod.stationify | grep versionName | tr -d '\r')"
adb shell pm grant com.ctmhod.stationify android.permission.ACCESS_FINE_LOCATION >/dev/null 2>&1
adb shell pm grant com.ctmhod.stationify android.permission.POST_NOTIFICATIONS >/dev/null 2>&1
adb logcat -c
bash ci/qa-update-flow.sh latest-version 2>&1 | tail -15 | tee -a $R
mkdir -p out/shots-latest; cp shots/* out/shots-latest/ 2>/dev/null
adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb pull /sdcard/u.xml out/ui-latest.xml >/dev/null 2>&1
grep -q 'text="You are on the latest version"' out/ui-latest.xml && log "PASS latest text" || log "FAIL latest text"
grep -q 'newest version' out/ui-latest.xml && log "FAIL old text present" || log "PASS old text gone"
grep -q 'text="Check updates"' out/ui-latest.xml && log "PASS title Check updates" || log "FAIL title"
log "=== update available (0.0.1 build)"
adb install -r old1/app-x86_64-debug.apk 2>&1 | tee -a $R
adb shell pm grant com.ctmhod.stationify android.permission.ACCESS_FINE_LOCATION >/dev/null 2>&1
rm -rf shots
bash ci/qa-update-flow.sh update-available 2>&1 | tail -25 | tee -a $R
mkdir -p out/shots-avail; cp shots/* out/shots-avail/ 2>/dev/null
adb logcat -d > out/logcat.txt
grep -q "FATAL EXCEPTION" out/logcat.txt && log "FATAL" || log "NO FATAL"
