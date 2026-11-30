#!/usr/bin/env bash
# Stationify QA: stuck loading bar fix + empty-home layout.
# 1. Seed a stale ACTIVE_DOWNLOADS id (simulates the user's stuck state) -> bar must be GONE on launch.
# 2. Screenshot the empty home: no bar at top, onboarding block right under the search bar.
# Content rule (user): no music in screenshots - no station content is loaded here at all.
set -uo pipefail

SHOTS=./shots-stuckbar
mkdir -p "$SHOTS"
PKG=com.ctmhod.stationify
PREFS=/data/data/$PKG/shared_prefs/${PKG}_preferences.xml
R="$SHOTS/report.txt"; : > "$R"
log(){ echo "$*" | tee -a "$R"; }
shot(){ adb shell screencap -p /sdcard/shot.png && adb pull /sdcard/shot.png "$SHOTS/$1" >/dev/null && echo "captured $1"; }

adb wait-for-device
adb shell input keyevent 82 || true

adb install -r app/build/outputs/apk/debug/app-arm64-v8a-debug.apk || exit 1

# Launch once so the app creates its prefs, then seed a stale download id.
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null
sleep 8
adb shell am force-stop $PKG
sleep 1
adb shell "run-as $PKG sh -c \"cat > $PREFS\"" <<'EOF'
<?xml version='1.0' encoding='utf-8' standalone='yes' ?>
<map>
    <string name="ACTIVE_DOWNLOADS">987654321,</string>
</map>
EOF
log "seeded stale ACTIVE_DOWNLOADS=987654321"

# Relaunch: the fix must prune the stale id and keep the bar hidden.
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null
sleep 8
shot 01-empty-home.png
log "-- pref after relaunch:"
adb shell "run-as $PKG cat $PREFS" | tee -a "$R" || true
if adb shell "run-as $PKG cat $PREFS" | grep -q "987654321"; then
  log "FAIL stale id still stored"
else
  log "PASS stale id pruned from prefs"
fi

# Bar pixels: the indeterminate bar is a dark strip at the very top of the content area.
# Check via uiautomator for the ProgressBar visibility instead of pixels.
adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1
adb pull /sdcard/u.xml "$SHOTS/home.xml" >/dev/null 2>&1 || true
if grep -q 'resource-id="com.ctmhod.stationify:id/download_progress_indicator"' "$SHOTS/home.xml" 2>/dev/null; then
  log "FAIL download_progress_indicator still in visible tree"
else
  log "PASS download_progress_indicator not visible"
fi

adb shell am force-stop $PKG
exit 0
