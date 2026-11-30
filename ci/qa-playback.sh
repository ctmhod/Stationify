#!/usr/bin/env bash
# Playback continuity QA (fix-playback-restart):
#   1) reopening the app must NOT restart the playing stream
#   2) leaving Settings and coming back must NOT restart the playing stream
#   3) the play button must flip to the stop symbol immediately after a play tap (no 1-2s lag)
# Content rule (user): no music in screenshots - search a Quran radio station only.
set -uo pipefail
OUT=shots-playback; mkdir -p "$OUT"; R="$OUT/report.txt"; : > "$R"
PKG=com.ctmhod.stationify
log(){ echo "$*" | tee -a "$R"; }
shot(){ adb exec-out screencap -p > "$OUT/$1" 2>/dev/null; log "captured $1"; }

find_xy() {
  adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || true
  adb pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1 || true
  RID="$1" python3 - <<'PYEOF'
import re, os
rid = os.environ['RID']
xml = open('/tmp/ui.xml', encoding='utf-8', errors='ignore').read()
m = re.search(r'resource-id="com\.ctmhod\.stationify:id/%s"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"' % rid, xml)
if not m:
    m = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"[^>]*resource-id="com\.ctmhod\.stationify:id/%s"' % rid, xml)
if m:
    print((int(m.group(1))+int(m.group(3)))//2, (int(m.group(2))+int(m.group(4)))//2)
PYEOF
}

session_state() {  # prints "state position" of the app's media session
  adb shell dumpsys media_session > /tmp/ms.txt 2>/dev/null
  python3 - <<'PYEOF'
import re
txt = open('/tmp/ms.txt', encoding='utf-8', errors='ignore').read()
i = txt.find('com.ctmhod.stationify')
block = txt[i-200:i+3000] if i >= 0 else ''
m = re.search(r'state=PlaybackState\s*\{state=(\d+),\s*position=(-?\d+)', block)
print(m.group(1), m.group(2)) if m else print('none -1')
PYEOF
}

adb wait-for-device
adb install -r app/build/outputs/apk/debug/app-arm64-v8a-debug.apk >/dev/null 2>&1 || adb install -r app/build/outputs/apk/debug/app-universal-debug.apk >/dev/null 2>&1
adb shell am force-stop $PKG
adb logcat -c

# === start playback of a Quran station ===
adb shell am start -n $PKG/.MainActivity >/dev/null
sleep 8
sbox=$(find_xy search_box_card); log "search box at: $sbox"
[ -n "$sbox" ] && adb shell input tap $sbox
sleep 2
adb shell input text "quran"
sleep 10
adb shell input keyevent 4
sleep 2
adb shell uiautomator dump /sdcard/res.xml >/dev/null 2>&1 || true
adb pull /sdcard/res.xml /tmp/res.xml >/dev/null 2>&1 || true
rxy=$(python3 - <<'PYEOF'
import re
xml = open('/tmp/res.xml', encoding='utf-8', errors='ignore').read()
items = re.findall(r'text="[^"]*[Qq]uran[^"]*"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', xml)
if items:
    x1,y1,x2,y2 = [int(v) for v in items[0]]
    print((x1+x2)//2, (y1+y2)//2)
PYEOF
)
log "first quran result at: $rxy"
if [ -z "$rxy" ]; then shot 99-no-result.png; log "FAIL no quran search result"; log DONE; exit 0; fi
adb shell input tap $rxy
sleep 6
allowxy=$(adb shell uiautomator dump /sdcard/a.xml >/dev/null 2>&1; adb pull /sdcard/a.xml /tmp/a.xml >/dev/null 2>&1; grep -o 'text="Allow"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"' /tmp/a.xml 2>/dev/null | head -1)
if [ -n "$allowxy" ]; then
  axy=$(python3 -c "import re;m=re.search(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]','$allowxy');print((int(m.group(1))+int(m.group(3)))//2,(int(m.group(2))+int(m.group(4)))//2)" 2>/dev/null || true)
  [ -n "$axy" ] && adb shell input tap $axy && log "battery prompt accepted"
fi
sleep 15
st=$(session_state); log "initial session: $st"
case "$st" in 3\ *) log "PASS playback started" ;; *) log "FAIL playback not started ($st)" ;; esac
shot 10-playing.png

# === 1) background + reopen must not restart the stream ===
read s1 p1 <<<"$(session_state)"
adb shell input keyevent 3
sleep 3
adb logcat -c
adb shell am start -n $PKG/.MainActivity >/dev/null
sleep 6
read s2 p2 <<<"$(session_state)"
log "reopen: pos $p1 -> $p2 (state $s1 -> $s2)"
if adb logcat -d | grep -q "Preparing player fresh"; then log "FAIL stream re-prepared on app reopen"; else log "PASS no re-prepare on app reopen"; fi
if [ "$p2" -gt "$p1" ] && [ "$s2" = "3" ]; then log "PASS position advanced across reopen"; else log "FAIL position/state broken across reopen ($p1->$p2, state $s2)"; fi
shot 11-after-reopen.png

# === 2) Settings round trip must not restart the stream ===
read s3 p3 <<<"$(session_state)"
sb=$(find_xy settings_button); log "settings button at: $sb"
adb logcat -c
[ -n "$sb" ] && adb shell input tap $sb
sleep 3
shot 12-settings.png
adb shell input keyevent 4
sleep 6
read s4 p4 <<<"$(session_state)"
log "settings round trip: pos $p3 -> $p4 (state $s3 -> $s4)"
if adb logcat -d | grep -q "Preparing player fresh"; then log "FAIL stream re-prepared after Settings"; else log "PASS no re-prepare after Settings"; fi
if [ "$p4" -gt "$p3" ] && [ "$s4" = "3" ]; then log "PASS position advanced across Settings"; else log "FAIL position/state broken across Settings ($p3->$p4, state $s4)"; fi
shot 13-after-settings.png

# === 3) play button flips immediately on tap ===
pb=$(find_xy player_play_button); log "sheet play button at: $pb"
[ -n "$pb" ] && adb shell input tap $pb   # stop
sleep 3
shot 20-stopped.png
# start again via the station card (sheet hides on stop): tap the card area
card=$(adb shell uiautomator dump /sdcard/c.xml >/dev/null 2>&1; adb pull /sdcard/c.xml /tmp/c.xml >/dev/null 2>&1; python3 - <<'PYEOF'
import re
xml = open('/tmp/c.xml', encoding='utf-8', errors='ignore').read()
m = re.search(r'resource-id="com\.ctmhod\.stationify:id/station_card_layout"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', xml)
if m:
    print((int(m.group(1))+int(m.group(3)))//2, (int(m.group(2))+int(m.group(4)))//2)
PYEOF
)
log "station card at: $card"
[ -n "$card" ] && adb shell input tap $card
sleep 1
shot 21-right-after-play-tap.png   # button must already show the stop symbol
sleep 10
shot 22-playing-again.png
st2=$(session_state); log "after re-play: $st2"
case "$st2" in 3\ *) log "PASS playback restarted after stop" ;; 2\ *) log "PASS buffering after re-play tap (state 2)" ;; *) log "FAIL no playback after re-play tap ($st2)" ;; esac

adb logcat -d > "$OUT/logcat.txt"
grep -c "keeping current stream" "$OUT/logcat.txt" | sed 's/^/guard-hits: /' | tee -a "$R"
grep -c "Preparing player fresh" "$OUT/logcat.txt" | sed 's/^/fresh-prepares: /' | tee -a "$R"
log DONE
