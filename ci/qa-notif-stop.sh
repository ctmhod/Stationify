#!/usr/bin/env bash
# Notification-X QA (v0.2.19): the stop (X) button on the media notification must
#   1) stop playback and remove the notification
#   2) keep every saved station - nothing may disappear from the home list
# Two scenarios: two stations saved (the playing one is stopped), and one station saved.
# Content rule (user): no music in screenshots - Quran radio stations only.
set -uo pipefail
OUT=shots-notif-stop; mkdir -p "$OUT"; R="$OUT/report.txt"; : > "$R"
PKG=com.ctmhod.stationify
log(){ echo "$*" | tee -a "$R"; }
shot(){ adb exec-out screencap -p > "$OUT/$1" 2>/dev/null; log "captured $1"; }
dump(){ adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || true; adb pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1 || true; }

session_state() {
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

app_notifications() {
  adb shell dumpsys notification > /tmp/nd.txt 2>/dev/null
  grep -c "NotificationRecord.*pkg=com.ctmhod.stationify " /tmp/nd.txt || true
}

list_results() {
  dump
  python3 - <<'PYEOF'
import xml.etree.ElementTree as ET, re
root = ET.parse('/tmp/ui.xml').getroot()
seen = set()
for n in root.iter('node'):
    t = n.get('text') or ''
    if 'quran' not in t.lower() or t.strip().lower() == 'quran':
        continue
    rid = n.get('resource-id') or ''
    if 'search' in rid:
        continue
    m = re.match(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]', n.get('bounds') or '')
    if not m or t in seen:
        continue
    seen.add(t)
    x1,y1,x2,y2 = map(int, m.groups())
    print(f"{t}\t{(x1+x2)//2}\t{(y1+y2)//2}")
PYEOF
}

card_of() {
  dump
  NAME="$1" python3 - <<'PYEOF'
import xml.etree.ElementTree as ET, re, os
name = os.environ['NAME']
root = ET.parse('/tmp/ui.xml').getroot()
def bounds(n):
    m = re.match(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]', n.get('bounds') or '')
    return tuple(map(int, m.groups())) if m else None
def texts(n):
    for d in n.iter('node'):
        yield d.get('text') or ''
for n in root.iter('node'):
    if (n.get('resource-id') or '').endswith('id/station_card'):
        if any(name in t for t in texts(n)):
            x1,y1,x2,y2 = bounds(n)
            print((x1+x2)//2, (y1+y2)//2)
            break
PYEOF
}

node_center() {
  dump
  RID="$1" python3 - <<'PYEOF'
import xml.etree.ElementTree as ET, re, os
rid = os.environ['RID']
root = ET.parse('/tmp/ui.xml').getroot()
for n in root.iter('node'):
    if (n.get('resource-id') or '').endswith('id/%s' % rid):
        m = re.match(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]', n.get('bounds') or '')
        if m:
            x1,y1,x2,y2 = map(int, m.groups())
            print((x1+x2)//2, (y1+y2)//2)
        break
PYEOF
}

text_center() {
  dump
  WANT="$1" python3 - <<'PYEOF'
import xml.etree.ElementTree as ET, re, os
want = os.environ['WANT'].lower()
root = ET.parse('/tmp/ui.xml').getroot()
for n in root.iter('node'):
    if (n.get('text') or '').strip().lower() == want:
        m = re.match(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]', n.get('bounds') or '')
        if m:
            x1,y1,x2,y2 = map(int, m.groups())
            print((x1+x2)//2, (y1+y2)//2)
        break
PYEOF
}

sheet_station_name() {
  dump
  python3 - <<'PYEOF'
import xml.etree.ElementTree as ET
root = ET.parse('/tmp/ui.xml').getroot()
for n in root.iter('node'):
    if (n.get('resource-id') or '').endswith('id/player_station_name'):
        print(n.get('text') or '')
        break
PYEOF
}

collection_state() {
  adb pull /sdcard/Android/data/$PKG/files/collection/collection.json /tmp/collection.json >/dev/null 2>&1 || true
  cp /tmp/collection.json "$OUT/collection-$1.json" 2>/dev/null || true
  python3 - <<'PYEOF'
import json
try:
    d = json.load(open('/tmp/collection.json', encoding='utf-8'))
    names = [s.get('name', '?') for s in d.get('stations', [])]
except Exception as e:
    print('count=UNREADABLE (%s)' % e)
    raise SystemExit
print('count=%d' % len(names))
for n in names:
    print('  - %s' % n)
PYEOF
}

collection_has() {
  python3 - "$1" <<'PYEOF'
import json, sys
want = sys.argv[1]
try:
    d = json.load(open('/tmp/collection.json', encoding='utf-8'))
    names = [s.get('name', '') for s in d.get('stations', [])]
except Exception:
    sys.exit(1)
sys.exit(0 if any(want == n for n in names) else 1)
PYEOF
}

wait_playing() {
  for i in $(seq 1 12); do
    st=$(session_state)
    case "$st" in 3\ *) return 0 ;; esac
    sleep 5
  done
  return 1
}

open_search() {
  sbox=$(node_center search_box_card)
  [ -n "$sbox" ] && adb shell input tap $sbox
  sleep 2
  for i in $(seq 1 25); do adb shell input keyevent 67; done
  adb shell input text "quran"
  sleep 10
  adb shell input keyevent 4
  sleep 2
}

search_fresh_pick() {
  open_search
  mapfile -t rows < <(list_results)
  for row in "${rows[@]}"; do
    IFS=$'\t' read -r n x y <<<"$row"
    local skip=0
    for used in "$@"; do [ "$n" = "$used" ] && skip=1; done
    [ "$skip" = "0" ] && { printf '%s\t%s\t%s\n' "$n" "$x" "$y"; return 0; }
  done
  return 1
}

pick_result() {
  adb shell input tap "$2" "$3"
  sleep 6
  axy=$(text_center "Allow")
  if [ -n "$axy" ]; then adb shell input tap $axy && log "battery prompt accepted"; sleep 2; fi
  if wait_playing "$1"; then
    log "PASS '$1' is playing"
    return 0
  fi
  log "FAIL '$1' did not start playing (state $(session_state))"
  shot "99-not-playing-$4.png"
  return 1
}

stop_action_center() {
  dump
  python3 - <<'PYEOF'
import xml.etree.ElementTree as ET, re
root = ET.parse('/tmp/ui.xml').getroot()
def bounds(n):
    m = re.match(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]', n.get('bounds') or '')
    return tuple(map(int, m.groups())) if m else None
rows = []
for n in root.iter('node'):
    pkg = n.get('package') or ''
    desc = (n.get('content-desc') or '').strip()
    text = (n.get('text') or '').strip()
    hay = (desc + ' ' + text).lower()
    if 'stop' not in hay:
        continue
    b = bounds(n)
    if not b:
        continue
    x1,y1,x2,y2 = b
    rows.append((0 if 'systemui' in pkg else 1, y1, (x1+x2)//2, (y1+y2)//2, pkg, desc or text))
for r in sorted(rows):
    print('%d %d %s %s' % (r[2], r[3], r[4], r[5]))
PYEOF
}

press_x() {
  adb shell input keyevent 3
  sleep 2
  adb shell cmd statusbar expand-notifications >/dev/null 2>&1
  sleep 4
  dump
  cp /tmp/ui.xml "$OUT/shade-$1.xml" 2>/dev/null || true
  shot "shade-$1.png"
  coords=$(stop_action_center | head -1)
  if [ -n "$coords" ]; then
    read cx cy _ <<<"$coords"
    log "X button at $cx,$cy - tapping it"
    adb shell input tap "$cx" "$cy"
  else
    log "NOTE X button not found in the shade dump - using the same broadcast the X sends"
    adb shell am broadcast -a com.google.android.exoplayer.stop -p $PKG >/dev/null 2>&1
  fi
  sleep 5
  adb shell cmd statusbar collapse >/dev/null 2>&1
  sleep 2
}

install_app() {
  adb install app/build/outputs/apk/debug/app-universal-debug.apk >/dev/null 2>&1 || adb install app/build/outputs/apk/debug/app-arm64-v8a-debug.apk >/dev/null 2>&1 || adb install app/build/outputs/apk/debug/app-debug.apk >/dev/null 2>&1
}

adb wait-for-device
adb uninstall $PKG >/dev/null 2>&1
install_app
adb shell am force-stop $PKG
adb logcat -c

# ============ scenario 1: two stations saved ============
adb shell am start -n $PKG/.MainActivity >/dev/null
sleep 8
IFS=$'\t' read -r NAME_A AX AY <<<"$(search_fresh_pick)"
[ -z "${NAME_A:-}" ] && { shot 99-no-results.png; log "FAIL no quran result for A"; log DONE; exit 0; }
log "station A: $NAME_A"
pick_result "$NAME_A" "$AX" "$AY" a || { log DONE; exit 0; }
IFS=$'\t' read -r NAME_B BX BY <<<"$(search_fresh_pick "$NAME_A")"
[ -z "${NAME_B:-}" ] && { shot 99-no-second.png; log "FAIL no second quran result for B"; log DONE; exit 0; }
log "station B: $NAME_B"
pick_result "$NAME_B" "$BX" "$BY" b || { log DONE; exit 0; }
sleep 3
shot 10-home-B-playing.png
log "--- collection before X ---"
collection_state before

adb logcat -c
press_x 1
st=$(session_state)
case "$st" in 3\ *|2\ *) log "FAIL playback still active after X ($st)" ;; *) log "PASS playback stopped after X ($st)" ;; esac
n=$(app_notifications)
[ "$n" = "0" ] && log "PASS the notification is gone after X" || log "FAIL $n notification(s) still posted after X"
shot 20-shade-after-x.png
log "--- collection after X ---"
collection_state after
if collection_has "$NAME_A" && collection_has "$NAME_B"; then
  log "PASS both stations are still in the saved list after X"
else
  log "FAIL a station disappeared from the saved list after X"
fi
adb shell am start -n $PKG/.MainActivity >/dev/null
sleep 6
shot 21-home-after-x.png
cardA=$(card_of "$NAME_A"); cardB=$(card_of "$NAME_B")
[ -n "$cardA" ] && [ -n "$cardB" ] && log "PASS both station cards are on the home screen after X" || log "FAIL a station card is missing from the home screen after X (A='${cardA:-none}' B='${cardB:-none}')"
sheet=$(sheet_station_name)
log "mini player after X shows: '$sheet'"
adb logcat -d > "$OUT/logcat-scenario1.txt"
adb shell dumpsys notification > "$OUT/notification-after-x.txt" 2>/dev/null || true

# ============ scenario 2: one station saved (fresh install) ============
adb uninstall $PKG >/dev/null 2>&1
install_app
adb shell am force-stop $PKG
adb shell am start -n $PKG/.MainActivity >/dev/null
sleep 8
IFS=$'\t' read -r NAME_C CX CY <<<"$(search_fresh_pick)"
[ -z "${NAME_C:-}" ] && { shot 99-no-single.png; log "FAIL no quran result for C"; log DONE; exit 0; }
log "single station: $NAME_C"
pick_result "$NAME_C" "$CX" "$CY" c || { log DONE; exit 0; }
sleep 3
log "--- single station collection before X ---"
collection_state single-before
adb logcat -c
press_x 2
st=$(session_state)
case "$st" in 3\ *|2\ *) log "FAIL playback still active after X (single) ($st)" ;; *) log "PASS playback stopped after X (single) ($st)" ;; esac
log "--- single station collection after X ---"
collection_state single-after
if collection_has "$NAME_C"; then
  log "PASS the single station is still saved after X"
else
  log "FAIL the single station disappeared from the saved list after X"
fi
adb shell am start -n $PKG/.MainActivity >/dev/null
sleep 6
shot 30-home-after-x-single.png
cardC=$(card_of "$NAME_C")
[ -n "$cardC" ] && log "PASS the single station card is on the home screen after X" || log "FAIL the single station card is missing from the home screen after X"
adb logcat -d > "$OUT/logcat-scenario2.txt"

log DONE
