#!/usr/bin/env bash
# Top download bar removed: even with a stale ACTIVE_DOWNLOADS id seeded, nothing shows under the top bar.
set -uo pipefail
OUT=shots-nobar; mkdir -p "$OUT"; R="$OUT/report.txt"; : > "$R"
PKG=com.ctmhod.stationify
log(){ echo "$*" | tee -a "$R"; }
adb wait-for-device
adb install -r app/build/outputs/apk/debug/app-universal-debug.apk >/dev/null 2>&1 || adb install -r app/build/outputs/apk/debug/app-debug.apk >/dev/null 2>&1
# seed a stale active-download id via run-as (debug build)
printf '<?xml version="1.0" encoding="utf-8" standalone="yes" ?>\n<map><string name="ACTIVE_DOWNLOADS">987654321</string></map>\n' > /tmp/sp.xml
adb shell "run-as $PKG sh -c 'mkdir -p shared_prefs && cat > shared_prefs/${PKG}_preferences.xml'" < /tmp/sp.xml || log "NOTE seed via run-as failed"
adb shell am force-stop $PKG
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
sleep 8
adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1; adb pull /sdcard/u.xml "$OUT/home.xml" >/dev/null 2>&1
adb exec-out screencap -p > "$OUT/01-home.png" 2>/dev/null
if grep -q "download_progress_indicator" "$OUT/home.xml"; then log "FAIL progress bar view present"; else log "PASS no progress bar view"; fi
if grep -c "Fatal\|FATAL" "$OUT/home.xml" >/dev/null 2>&1; then :; fi
adb logcat -d | grep -A2 "FATAL EXCEPTION" | grep -q "Process: $PKG" && log "FAIL FATAL EXCEPTION" || log "PASS no fatal exception"
adb shell input swipe 540 1000 540 400 300 >/dev/null 2>&1; sleep 2
adb exec-out screencap -p > "$OUT/02-home-scrolled.png" 2>/dev/null
adb logcat -d > "$OUT/logcat.txt"
log DONE
