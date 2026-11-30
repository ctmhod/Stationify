#!/usr/bin/env bash
# Stationify emulator QA for the v0.2.6 bug set:
#   1) adding a second station must complete quickly (no hang)
#   2) play/stop button must not flicker (no duplicate state churn during add + auto-play)
#   3) empty-home content sits slightly above center
# Content rule (user): no music in screenshots - search a Quran radio station only.
set -uo pipefail

SHOTS=./shots
mkdir -p "$SHOTS"
FAILURES=""

note_fail() {
  FAILURES="$FAILURES\n$1"
  echo "FAIL: $1"
}

shot() {
  adb shell screencap -p /sdcard/shot.png
  adb pull /sdcard/shot.png "$SHOTS/$1" >/dev/null
  echo "captured $1"
}

find_xy() {
  adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || true
  adb pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1 || true
  RID="$1" python3 - <<'PYEOF'
import re, os
rid = os.environ['RID']
xml = open('/tmp/ui.xml', encoding='utf-8', errors='ignore').read()
m = re.search(r'resource-id="com\.ctmhod\.stationify:id/%s"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"' % rid, xml)
if m:
    print((int(m.group(1))+int(m.group(3)))//2, (int(m.group(2))+int(m.group(4)))//2)
PYEOF
}

tap_text() {
  adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || true
  adb pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1 || true
  LABEL="$1" python3 - <<'PYEOF'
import re, os
label = os.environ['LABEL']
xml = open('/tmp/ui.xml', encoding='utf-8', errors='ignore').read()
m = re.search(r'text="%s"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"' % re.escape(label), xml)
if not m:
    m = re.search(r'text="[^"]*%s[^"]*"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"' % re.escape(label), xml)
if m:
    print((int(m.group(1))+int(m.group(3)))//2, (int(m.group(2))+int(m.group(4)))//2)
PYEOF
}

sheet_visible() {
  # prints "yes" when the mini-player play button is on screen, "no" otherwise
  adb shell uiautomator dump /sdcard/sheet.xml >/dev/null 2>&1 || true
  adb pull /sdcard/sheet.xml /tmp/sheet.xml >/dev/null 2>&1 || true
  python3 - <<'PYEOF'
import re
try:
    xml = open('/tmp/sheet.xml', encoding='utf-8', errors='ignore').read()
except Exception:
    print('no'); raise SystemExit
m = re.search(r'resource-id="com\.ctmhod\.stationify:id/player_play_button"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', xml)
if not m:
    m2 = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"[^>]*resource-id="com\.ctmhod\.stationify:id/player_play_button"', xml)
    m = m2
if m and int(m.group(2)) < 1900 and int(m.group(4)) > 0:
    print('yes')
else:
    print('no')
PYEOF
}

station_count() {
  adb pull /sdcard/Android/data/com.ctmhod.stationify/files/collection/collection.json /tmp/collection.json >/dev/null 2>&1 || true
  python3 - <<'PYEOF'
import json, os
try:
    data = json.load(open('/tmp/collection.json'))
    print(len(data.get('stations', [])))
except Exception:
    print(0)
PYEOF
}

search_and_tap_result() {
  # $1 = result index (0-based) to tap
  WANT="$1"
  sbox=$(find_xy search_box_card)
  echo "search box at: $sbox"
  [ -n "$sbox" ] && adb shell input tap $sbox
  sleep 2
  adb shell input text "quran"
  sleep 10
  adb shell input keyevent 4
  sleep 2
  adb shell uiautomator dump /sdcard/res.xml >/dev/null 2>&1 || true
  adb pull /sdcard/res.xml /tmp/res.xml >/dev/null 2>&1 || true
  WANT="$WANT" python3 - <<'PYEOF' > /tmp/result_xy.txt
import re, os
want = int(os.environ['WANT'])
xml = open('/tmp/res.xml', encoding='utf-8', errors='ignore').read()
m = re.search(r'resource-id="com\.ctmhod\.stationify:id/station_search_result_list".*?</androidx\.recyclerview\.widget\.RecyclerView>', xml, re.S)
items = []
if m:
    items = re.findall(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"[^>]*>', m.group(0))
# fall back: every list-item-ish node with a station name text
if not items:
    items = re.findall(r'text="[^"]*[Qq]uran[^"]*"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', xml)
if len(items) > want:
    x1, y1, x2, y2 = [int(v) for v in items[want]]
    print((x1+x2)//2, (y1+y2)//2)
PYEOF
  rxy=$(cat /tmp/result_xy.txt)
  echo "tapping search result $WANT at: $rxy"
  if [ -z "$rxy" ]; then
    shot "99-no-result-$WANT.png"
    note_fail "search result $WANT not found"
    return 1
  fi
  adb shell input tap $rxy
  return 0
}

adb wait-for-device
adb shell input keyevent 82 || true
adb logcat -c || true

adb install -r app/build/outputs/apk/debug/app-arm64-v8a-debug.apk

# === empty-home layout: content must sit slightly above center ===
adb shell am start -n com.ctmhod.stationify/.MainActivity
# flash regression: in the first seconds after launch the sheet must never appear on an empty home
flash_seen=""
for i in $(seq 1 10); do
  [ "$(sheet_visible)" = "yes" ] && { flash_seen=1; break; }
  sleep 1
done
if [ -n "$flash_seen" ]; then
  note_fail "mini-player sheet flashed after launch (want hidden from the start)"
else
  echo "SHEET_AT_LAUNCH=hidden (ok, no flash)"
fi
shot 20-empty-home.png
# the black mini-player sheet must NOT be visible on an empty home
if [ "$(sheet_visible)" = "yes" ]; then
  note_fail "mini-player sheet visible on empty home (want hidden)"
else
  echo "SHEET_ON_EMPTY_HOME=hidden (ok)"
fi
adb shell uiautomator dump /sdcard/ob.xml >/dev/null 2>&1 || true
adb pull /sdcard/ob.xml /tmp/ob.xml >/dev/null 2>&1 || true
python3 - <<'PYEOF'
import re
xml = open('/tmp/ob.xml', encoding='utf-8', errors='ignore').read()
m = re.search(r'resource-id="com\.ctmhod\.stationify:id/onboarding_waves"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', xml)
s = re.search(r'resource-id="com\.ctmhod\.stationify:id/onboarding_step_3"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', xml)
if m and s:
    top = int(m.group(2)); bottom = int(s.group(4))
    print(f"ONBOARDING_TOP={top} ONBOARDING_BOTTOM={bottom}")
else:
    print("ONBOARDING_NOT_FOUND")
PYEOF

# === search mode on the empty home: step cards hidden, waves + headline centered above the keyboard ===
echo "--- search-focused empty home ---"
sbox=$(find_xy search_box_card)
echo "search box at: $sbox"
[ -n "$sbox" ] && adb shell input tap $sbox
sleep 5
shot 23-search-focused.png
adb shell uiautomator dump /sdcard/sm.xml >/dev/null 2>&1 || true
adb pull /sdcard/sm.xml /tmp/sm.xml >/dev/null 2>&1 || true
sm_step1=$(python3 - <<'PYEOF'
import re
xml = open('/tmp/sm.xml', encoding='utf-8', errors='ignore').read()
waves = re.search(r'onboarding_waves"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', xml)
print(('step1:PRESENT' if 'onboarding_step_1' in xml else 'step1:hidden') + (' waves:MISSING' if not waves else ' waves:%s' % (waves.groups(),)))
PYEOF
)
echo "SEARCHMODE $sm_step1"
case "$sm_step1" in
  step1:hidden*waves:*) echo "SEARCHMODE_CARDS=hidden, waves visible (ok)" ;;
  *) note_fail "search mode on empty home wrong: $sm_step1" ;;
esac
# close the keyboard: the step cards must come back
adb shell input keyevent 4
sleep 3
shot 23b-search-closed.png
adb shell uiautomator dump /sdcard/sm2.xml >/dev/null 2>&1 || true
adb pull /sdcard/sm2.xml /tmp/sm2.xml >/dev/null 2>&1 || true
if grep -q 'onboarding_step_1' /tmp/sm2.xml; then
  echo "SEARCHMODE_RESTORED=cards visible again (ok)"
else
  note_fail "step cards did not return after closing search"
fi

# === add station 1 ===
echo "--- add station 1 ---"
search_and_tap_result 0 || true
sleep 6
shot 21a-after-add1-tap.png
# accept battery prompt if it appears
allowxy=$(tap_text "Allow")
if [ -n "$allowxy" ]; then
  echo "accepting battery prompt at $allowxy"
  adb shell input tap $allowxy
fi
sleep 12
shot 21b-station1.png
# while playing, the sheet must be visible
if [ "$(sheet_visible)" = "yes" ]; then
  echo "SHEET_WHILE_PLAYING=visible (ok)"
else
  note_fail "mini-player sheet NOT visible while playing (want visible)"
fi
# stop playback: the sheet must hide again
playxy=$(find_xy player_play_button)
echo "sheet play/stop button at: $playxy"
[ -n "$playxy" ] && adb shell input tap $playxy
sleep 6
shot 21c-stopped.png
# steady state (unchanged from v0.2.5): with a station in the collection, the sheet stays visible even when stopped
if [ "$(sheet_visible)" = "yes" ]; then
  echo "SHEET_AFTER_STOP=visible (ok, steady state preserved)"
else
  note_fail "mini-player sheet hidden after stop with a station present (steady state changed)"
fi
count1=$(station_count)
echo "station count after add 1: $count1 (want 1)"
[ "$count1" = "1" ] || note_fail "first station was not added (count=$count1)"

# === add station 2: must not hang ===
echo "--- add station 2 ---"
adb logcat -c || true
add2_start=$(date +%s)
search_and_tap_result 1 || true
sleep 4
shot 22a-after-add2-tap.png
# poll for the second station for up to 45 seconds
added2=""
for i in $(seq 1 15); do
  c=$(station_count)
  if [ "$c" -ge 2 ] 2>/dev/null; then added2="$c"; break; fi
  sleep 3
done
add2_end=$(date +%s)
echo "ADD2_SECONDS=$((add2_end - add2_start)) count=$added2"
if [ -z "$added2" ]; then
  note_fail "second station was not added within 45 seconds (add hangs)"
elif [ $((add2_end - add2_start)) -gt 25 ]; then
  note_fail "second station took $((add2_end - add2_start))s to add (>25s, too slow)"
fi
sleep 12
shot 22b-station2.png

# === flicker evidence: state churn and collection saves during the add+autoplay window ===
adb shell dumpsys logcat >/dev/null 2>&1 || true
adb logcat -d > "$SHOTS/qa-add-station-logcat.txt" || true
python3 - <<'PYEOF'
import re
lines = open('shots/qa-add-station-logcat.txt', encoding='utf-8', errors='ignore').read().splitlines()
state_changes = [l for l in lines if 'Playback State changed' in l]
saves = [l for l in lines if 'Saving collection of radio stations' in l]
crashes = [l for l in lines if 'FATAL EXCEPTION' in l]
print(f"STATE_CHANGE_EVENTS={len(state_changes)}")
print(f"COLLECTION_SAVES={len(saves)}")
print(f"FATAL_CRASHES={len(crashes)}")
for l in state_changes[:40]:
    print("STATE:", l.strip()[-90:])
PYEOF

# final state: playback of station 2 should be running or buffering
final_count=$(station_count)
echo "final station count: $final_count (want 2)"
[ "$final_count" = "2" ] || note_fail "final station count is $final_count, want 2"

crashes=$(grep -c 'FATAL EXCEPTION' "$SHOTS/qa-add-station-logcat.txt" || true)
[ "$crashes" = "0" ] || note_fail "$crashes fatal crash(es) in logcat"

echo "=== QA RESULT ==="
if [ -n "$FAILURES" ]; then
  printf "FAILURES:%b\n" "$FAILURES"
  exit 1
fi
echo "ALL CHECKS PASSED"
