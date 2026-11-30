#!/usr/bin/env bash
# Delete-while-playing QA (fix-delete-playing, v0.2.11):
#   1) deleting the CURRENTLY PLAYING station stops playback immediately:
#      session drops to stopped, the play button flips back to the triangle,
#      and the mini player switches to a remaining station (no ghost entry)
#   2) regression: deleting a NON-playing station must NOT stop playback
# Content rule (user): no music in screenshots - search a Quran radio station only.
set -uo pipefail
OUT=shots-delete-playing; mkdir -p "$OUT"; R="$OUT/report.txt"; : > "$R"
PKG=com.ctmhod.stationify
log(){ echo "$*" | tee -a "$R"; }
shot(){ adb exec-out screencap -p > "$OUT/$1" 2>/dev/null; log "captured $1"; }
dump(){ adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || true; adb pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1 || true; }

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

# distinct quran search results: prints "name<TAB>cx<TAB>cy" per row (skips the query echo in the search box)
list_results() {
  dump
  python3 - <<'PYEOF'
import xml.etree.ElementTree as ET
root = ET.parse('/tmp/ui.xml').getroot()
seen = set()
for n in root.iter('node'):
    t = n.get('text') or ''
    if 'quran' not in t.lower() or t.strip().lower() == 'quran':
        continue
    rid = n.get('resource-id') or ''
    if 'search' in rid:
        continue
    b = n.get('bounds')
    import re
    m = re.match(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]', b or '')
    if not m:
        continue
    x1,y1,x2,y2 = map(int, m.groups())
    if t in seen:
        continue
    seen.add(t)
    print(f"{t}\t{(x1+x2)//2}\t{(y1+y2)//2}")
PYEOF
}

# center of the station CARD (home list) that contains the given station name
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
            print((x1+x2)//2, (y1+y2)//2, x1, x2)
            break
PYEOF
}

node_center() {  # by resource-id suffix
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

text_center() {  # by exact-ish text match (dialog buttons)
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

sheet_station_name() {  # text shown in the mini player / sheet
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

wait_playing() {  # $1 label; returns 0 when session reached state 3
  for i in $(seq 1 12); do
    st=$(session_state)
    case "$st" in 3\ *) return 0 ;; esac
    sleep 5
  done
  return 1
}

pick_result() {  # $1 name (must be unique in list), $2 cx, $3 cy - tap a search result and wait for playback
  adb shell input tap "$2" "$3"
  sleep 6
  axy=$(text_center "Allow")
  if [ -n "$axy" ]; then adb shell input tap $axy && log "battery prompt accepted"; sleep 2; fi
  local ok=0
  for i in $(seq 1 12); do
    st=$(session_state)
    sheet=$(sheet_station_name)
    case "$st" in 3\ *) [ "$sheet" = "$1" ] && { ok=1; break; } ;; esac
    sleep 5
  done
  if [ "$ok" = "1" ]; then
    log "PASS '$1' started playing from search"
    return 0
  fi
  log "FAIL '$1' did not become the playing station (state $st, sheet '$sheet')"
  shot "99-not-playing-$4.png"
  return 1
}

# search_fresh_pick: re-open search (results are replaced by the home screen after
# every pick, so result coordinates from an earlier search are stale) and print
# "name<TAB>cx<TAB>cy" for the first result not in the exclusion list ($@)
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

open_search() {  # focus the search box, clear any old query, type quran
  sbox=$(node_center search_box_card)
  [ -n "$sbox" ] && adb shell input tap $sbox
  sleep 2
  for i in $(seq 1 25); do adb shell input keyevent 67; done   # DEL x25 clears an old query
  adb shell input text "quran"
  sleep 10
  adb shell input keyevent 4
  sleep 2
}

swipe_delete() {  # $1 station name - swipe its card away and confirm the Remove dialog
  coords=$(card_of "$1")
  if [ -z "$coords" ]; then cp /tmp/ui.xml "$OUT/debug-no-card-$2.xml" 2>/dev/null; log "FAIL card for '$1' not found on home (dump saved)"; return 1; fi
  read cx cy x1 x2 <<<"$coords"
  log "card for '$1': center $cx,$cy"
  adb shell input swipe $((cx + (x2-cx)/4)) $cy $((x1 + (x2-x1)/8)) $cy 400
  sleep 2
  shot "pre-confirm-$2.png"
  rxy=$(text_center "Remove")
  if [ -z "$rxy" ]; then log "FAIL remove dialog did not appear for '$1'"; return 1; fi
  adb shell input tap $rxy
  sleep 2
  return 0
}

adb wait-for-device
adb uninstall $PKG >/dev/null 2>&1
adb install app/build/outputs/apk/debug/app-arm64-v8a-debug.apk >/dev/null 2>&1 || adb install app/build/outputs/apk/debug/app-universal-debug.apk >/dev/null 2>&1
adb shell am force-stop $PKG
adb logcat -c

# === add two stations (A then B); B ends up playing ===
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

# picking a search result already returns to the home list (A + B, B playing)
sleep 3
shot 10-home-B-playing.png

# === 1) delete the CURRENTLY PLAYING station (B) ===
adb logcat -c
if swipe_delete "$NAME_B" playing; then
  STOPPED=0
  for i in $(seq 1 8); do
    st=$(session_state)
    case "$st" in 3\ *|2\ *) sleep 3 ;; *) STOPPED=1; break ;; esac
  done
  if [ "$STOPPED" = "1" ]; then log "PASS deleting the playing station stopped playback ($st)"; else log "FAIL still playing/buffering after deleting the playing station ($st)"; fi
  sleep 8   # the keep-alive watchdog must not resurrect anything
  st2=$(session_state)
  case "$st2" in 3\ *|2\ *) log "FAIL playback came back after the delete ($st2)" ;; *) log "PASS playback stays stopped after the delete ($st2)" ;; esac
  if adb logcat -d | grep -q "no longer in the collection"; then log "PASS service logged the removed-station stop"; else log "NOTE service stop log line not found in logcat"; fi
  sheet=$(sheet_station_name)
  if [ "$sheet" = "$NAME_A" ]; then log "PASS mini player switched to the remaining station ('$sheet')"; else log "FAIL mini player shows '$sheet' (expected '$NAME_A')"; fi
  shot 20-after-delete-playing.png   # button must show the triangle, mini shows station A
fi

# === restart playback of A for the regression check ===
cardA=$(card_of "$NAME_A")
if [ -n "$cardA" ]; then
  read acx acy _ _ <<<"$cardA"
  adb shell input tap $acx $acy
  if wait_playing "$NAME_A"; then log "PASS re-started playback of A"; else log "FAIL could not re-start A ($(session_state))"; fi
else
  log "FAIL card A not found for re-play"
fi
shot 21-A-playing-again.png

# === add a third station C (switches playback to C), then delete non-playing A ===
IFS=$'\t' read -r NAME_C CX CY <<<"$(search_fresh_pick "$NAME_A" "$NAME_B")"
if [ -z "${NAME_C:-}" ]; then log "NOTE no third distinct result - reusing B as station C"
  IFS=$'\t' read -r NAME_C CX CY <<<"$(search_fresh_pick "$NAME_A")"; fi
[ -z "${NAME_C:-}" ] && { log "FAIL no station C available"; log DONE; exit 0; }
log "station C: $NAME_C"
pick_result "$NAME_C" "$CX" "$CY" c || { log DONE; exit 0; }
sleep 3

if swipe_delete "$NAME_A" nonplaying; then
  sleep 6
  st3=$(session_state)
  case "$st3" in 3\ *) log "PASS deleting a non-playing station did not stop playback ($st3)" ;; *) log "FAIL playback stopped when deleting a non-playing station ($st3)" ;; esac
  shot 30-after-delete-nonplaying.png
fi

adb logcat -d > "$OUT/logcat.txt"
log DONE
