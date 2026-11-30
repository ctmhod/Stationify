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
axy=$(adb shell uiautomator dump /sdcard/a.xml >/dev/null 2>&1; adb pull /sdcard/a.xml /tmp/a.xml >/dev/null 2>&1; python3 - <<'PYEOF'
import re
xml = open('/tmp/a.xml', encoding='utf-8', errors='ignore').read()
m = re.search(r'text="[Aa][Ll][Ll][Oo][Ww]"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', xml)
if not m:
    m = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"[^>]*text="[Aa][Ll][Ll][Oo][Ww]"', xml)
if m:
    print((int(m.group(1))+int(m.group(3)))//2, (int(m.group(2))+int(m.group(4)))//2)
PYEOF
)
if [ -n "$axy" ]; then adb shell input tap $axy && log "battery prompt accepted at $axy"; fi
log "waiting for playback to reach state 3..."
PLAYING=0
for i in $(seq 1 12); do
  st=$(session_state)
  case "$st" in 3\ *) PLAYING=1; break ;; esac
  sleep 5
done
log "initial session: $st"
if [ "$PLAYING" = "1" ]; then log "PASS search-pick started playback with no second tap"; else shot 99-not-playing.png; log "FAIL search-pick did not start playback without a second tap ($st)"; adb logcat -d > "$OUT/logcat.txt"; log DONE; exit 0; fi
sleep 4
shot 10-playing.png

# === 0) no loading spinner on the play button (view removed) ===
adb shell uiautomator dump /sdcard/sp.xml >/dev/null 2>&1 || true
adb pull /sdcard/sp.xml /tmp/sp.xml >/dev/null 2>&1 || true
if grep -q "player_buffering_indicator" /tmp/sp.xml; then log "FAIL buffering spinner still present on the play button"; else log "PASS no buffering spinner on the play button"; fi

# === 1) background + reopen must not restart the stream ===
adb shell input keyevent 3
sleep 3
adb logcat -c
adb shell am start -n $PKG/.MainActivity >/dev/null
sleep 6
read s2 p2 <<<"$(session_state)"
log "reopen: state now $s2 (pos $p2)"
if adb logcat -d | grep -q "Preparing player fresh"; then log "FAIL stream re-prepared on app reopen"; else log "PASS no re-prepare on app reopen"; fi
if [ "$s2" = "3" ]; then log "PASS still playing after reopen"; else log "FAIL not playing after reopen (state $s2)"; fi
shot 11-after-reopen.png

# === 2) Settings round trip must not restart the stream ===
sb=$(find_xy settings_button); log "settings button at: $sb"
if [ -z "$sb" ]; then log "FAIL settings button not found"; else
adb logcat -c
adb shell input tap $sb
sleep 3
shot 12-settings.png
adb shell input keyevent 4
sleep 6
read s4 p4 <<<"$(session_state)"
log "settings round trip: state now $s4 (pos $p4)"
if adb logcat -d | grep -q "Preparing player fresh"; then log "FAIL stream re-prepared after Settings"; else log "PASS no re-prepare after Settings"; fi
if [ "$s4" = "3" ]; then log "PASS still playing after Settings"; else log "FAIL not playing after Settings (state $s4)"; fi
shot 13-after-settings.png
fi

# === 3) play button flips immediately on tap ===
pb=$(find_xy player_play_button); log "sheet play button at: $pb"
[ -n "$pb" ] && adb shell input tap $pb   # stop
sleep 1
shot 20-stopped.png   # triangle must be back right after the stop tap
# the stop must STICK: the keep-alive watchdog used to restart the stream ~10s after a manual stop
adb logcat -c
sleep 14
if adb logcat -d | grep -q "Preparing player fresh"; then log "FAIL playback restarted by itself after a manual stop"; else log "PASS stop sticks (no auto-restart)"; fi
st3=$(session_state)
case "$st3" in 3\ *|2\ *) log "FAIL still/again playing 15s after stop ($st3)" ;; *) log "PASS still stopped 15s after stop ($st3)" ;; esac
shot 20b-still-stopped.png
# start again via the station card (sheet hides on stop): tap the card area
card=$(adb shell uiautomator dump /sdcard/c.xml >/dev/null 2>&1; adb pull /sdcard/c.xml /tmp/c.xml >/dev/null 2>&1; python3 - <<'PYEOF'
import re
xml = open('/tmp/c.xml', encoding='utf-8', errors='ignore').read()
m = re.search(r'resource-id="com\.ctmhod\.stationify:id/station_card"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', xml)
if m:
    print((int(m.group(1))+int(m.group(3)))//2, (int(m.group(2))+int(m.group(4)))//2)
PYEOF
)
log "station card at: $card"
[ -n "$card" ] && adb shell input tap $card
sleep 1
shot 21-right-after-play-tap.png   # button must already show the stop symbol
# no flicker: once buffering(2)/playing(3) is published, the session state must never fall back to stopped(1) while loading
seen_live=0; flicker=0
for i in $(seq 1 16); do
  read fs fp <<<"$(session_state)"
  case "$fs" in 2|3) seen_live=1 ;; *) [ "$seen_live" = "1" ] && flicker=1 ;; esac
  sleep 1
done
if [ "$flicker" = "1" ]; then log "FAIL session state fell back to stopped while loading (button flicker)"; else log "PASS no state fallback while loading (flicker-free)"; fi
shot 22-playing-again.png
for i in $(seq 1 6); do
  st2=$(session_state)
  case "$st2" in 3\ *|2\ *) break ;; esac
  sleep 4
done
log "after re-play: $st2"
case "$st2" in 3\ *|2\ *) log "PASS playback restarting after stop+tap" ;; *) log "FAIL no playback after re-play tap ($st2)" ;; esac

adb logcat -d > "$OUT/logcat.txt"
grep -c "keeping current stream" "$OUT/logcat.txt" | sed 's/^/guard-hits: /' | tee -a "$R"
grep -c "Preparing player fresh" "$OUT/logcat.txt" | sed 's/^/fresh-prepares: /' | tee -a "$R"
log DONE
