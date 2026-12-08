#!/usr/bin/env bash
# Delete-while-playing QA (fix-delete-playing, v0.2.11):
#   1) deleting the CURRENTLY PLAYING station stops playback immediately:
#      session drops to stopped, the play button flips back to the triangle,
#      and the mini player switches to a remaining station (no ghost entry)
#   2) regression: deleting a NON-playing station must NOT stop playback
# Content rule (user): no music in screenshots - search a Quran radio station only.
set -uo pipefail
OUT=shots-persist; mkdir -p "$OUT"; R="$OUT/report.txt"; : > "$R"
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


count(){ adb pull /sdcard/Android/data/$PKG/files/collection/collection.json /tmp/c.json >/dev/null 2>&1; python3 -c "import json;print(len(json.load(open('/tmp/c.json')).get('stations',[])))" 2>/dev/null || echo "none"; }
names(){ dump; python3 - <<'PYEOF'
import xml.etree.ElementTree as ET
r=ET.parse('/tmp/ui.xml').getroot()
print(' | '.join((n.get('text') or '') for n in r.iter('node') if (n.get('resource-id') or '').endswith('id/station_name')))
PYEOF
}
check(){  # $1 label
  sleep 5; shot "$1.png"; log "== $1: file stations=$(count) ; home cards: $(names)"
}
adb wait-for-device
APK=$(ls app/build/outputs/apk/debug/*x86_64*.apk 2>/dev/null | head -1); [ -z "$APK" ] && APK=$(ls app/build/outputs/apk/debug/*.apk | head -1); log "apk $APK"
adb install -r "$APK" | tee -a "$R"
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS 2>/dev/null
adb shell am start -n $PKG/.MainActivity; sleep 6
sb=$(node_center search_box_card); adb shell input tap $sb; sleep 2
adb shell input text "quran"; sleep 10; adb shell input keyevent 4; sleep 2
list_results | tee -a "$R"
first=$(list_results | head -1 | cut -f2,3 | tr '\t' ' ')
adb shell input tap $first; sleep 12
for w in DENY Deny ALLOW; do c=$(text_center $w); [ -n "$c" ] && { adb shell input tap $c; sleep 2; break; }; done
check 10-after-add
adb shell input keyevent 3; sleep 3
adb shell am force-stop $PKG; sleep 2
adb shell am start -n $PKG/.MainActivity; sleep 8
for w in DENY Deny; do c=$(text_center $w); [ -n "$c" ] && { adb shell input tap $c; sleep 2; break; }; done
check 11-after-force-stop
adb shell input keyevent 3; sleep 3
adb shell am kill $PKG; sleep 2
adb shell am start -n $PKG/.MainActivity; sleep 8
for w in DENY Deny; do c=$(text_center $w); [ -n "$c" ] && { adb shell input tap $c; sleep 2; break; }; done
check 12-after-process-kill
adb install -r "$APK" | tee -a "$R"
adb shell am start -n $PKG/.MainActivity; sleep 8
for w in DENY Deny; do c=$(text_center $w); [ -n "$c" ] && { adb shell input tap $c; sleep 2; break; }; done
check 13-after-update-install
adb shell input keyevent 4; sleep 2
adb shell am start -n $PKG/.MainActivity; sleep 5
adb shell input keyevent 26; sleep 3; adb shell input keyevent 26; sleep 3; adb shell input keyevent 82
check 14-after-screen-off
adb logcat -d | grep -i "stationify\|Reading collection\|Error Reading\|Not saving" | tail -60 > "$OUT/logcat.txt"
log "logcat errors:"; grep -i "error reading\|not saving\|not writing" "$OUT/logcat.txt" | tee -a "$R"
