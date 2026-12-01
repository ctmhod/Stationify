#!/usr/bin/env bash
# Stationify targetSdk 36 QA on API 29 + API 36: same suite as ci/qa-emulator.sh, plus the
# Android 13+ notification-permission dialog before the battery prompt at first playback.
# Installs the universal APK (API 29 emulator images have no ARM translation).
# Content rule (user): no music in screenshots - search a Quran radio station only.
set -euo pipefail

SHOTS=./shots
mkdir -p "$SHOTS"

shot() {
  adb shell screencap -p /sdcard/shot.png
  adb pull /sdcard/shot.png "$SHOTS/$1" >/dev/null
  echo "captured $1"
}

adb wait-for-device
adb shell input keyevent 82 || true

adb install -r app/build/outputs/apk/debug/app-universal-debug.apk

# launcher icon: home screen, then app drawer scrolled down to S
adb shell input keyevent KEYCODE_HOME
sleep 2
shot 00-home.png
adb shell input swipe 540 1600 540 500
sleep 2
adb shell input swipe 540 1600 540 500
sleep 2
shot 00-icon-drawer.png
adb shell input keyevent KEYCODE_HOME
sleep 1

adb shell am start -n com.ctmhod.stationify/.MainActivity
sleep 12
shot 01-launch.png

# tap the centered search box (locate it via UI dump, fallback to fixed coords)
coords=""
adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || true
adb pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1 || true
if [ -f /tmp/ui.xml ]; then
  coords=$(python3 - <<'PYEOF'
import re
xml = open('/tmp/ui.xml', encoding='utf-8', errors='ignore').read()
m = re.search(r'resource-id="com\.ctmhod\.stationify:id/search_box_card"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', xml)
if m:
    x = (int(m.group(1)) + int(m.group(3))) // 2
    y = (int(m.group(2)) + int(m.group(4))) // 2
    print(f"{x} {y}")
PYEOF
)
fi
if [ -n "$coords" ]; then
  echo "tapping search box at $coords"
  adb shell input tap $coords
else
  echo "search box not found in UI dump, tapping fallback coords"
  adb shell input tap 540 960
fi
sleep 2
adb shell input text "quran"
sleep 8
# hide the keyboard so results are visible
adb shell input keyevent 4
sleep 2
shot 02-results.png

# tap the first search result -> notification permission (13+), then battery prompt
adb shell input tap 540 420
sleep 6
shot 03a-battery-prompt.png
# accept up to 3 system dialogs in order: POST_NOTIFICATIONS, then battery optimization
for attempt in 1 2 3; do
  coords=""
  adb shell uiautomator dump /sdcard/ui2.xml >/dev/null 2>&1 || true
  adb pull /sdcard/ui2.xml /tmp/ui2.xml >/dev/null 2>&1 || true
  if [ -f /tmp/ui2.xml ]; then
    coords=$(python3 - <<'PYEOF'
import re
xml = open('/tmp/ui2.xml', encoding='utf-8', errors='ignore').read()
for label in ('Allow', 'ALLOW', 'allow'):
    for m in re.finditer(r'text="%s"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"' % label, xml):
        x = (int(m.group(1)) + int(m.group(3))) // 2
        y = (int(m.group(2)) + int(m.group(4))) // 2
        print(f"{x} {y}")
        raise SystemExit
PYEOF
)
  fi
  if [ -z "$coords" ]; then
    echo "no dialog visible (attempt $attempt)"
    break
  fi
  echo "accepting dialog at $coords (attempt $attempt)"
  adb shell input tap $coords
  sleep 6
done
sleep 10
shot 03-playing.png

# === persistence test: force-stop, inspect storage, relaunch ===
echo "--- persistence: storage before force-stop ---"
adb shell ls -la /sdcard/Android/data/com.ctmhod.stationify/files/collection/ || true
adb shell cat /sdcard/Android/data/com.ctmhod.stationify/files/collection/collection.json | head -c 400 || true
adb shell am force-stop com.ctmhod.stationify
sleep 3
echo "--- persistence: storage after force-stop ---"
adb shell ls -la /sdcard/Android/data/com.ctmhod.stationify/files/collection/ || true
adb shell am start -n com.ctmhod.stationify/.MainActivity
sleep 10
shot 04-after-restart.png

# === station card tap: card has no play button now; tapping the card must start playback ===
adb shell uiautomator dump /sdcard/card.xml >/dev/null 2>&1 || true
adb pull /sdcard/card.xml /tmp/card.xml >/dev/null 2>&1 || true
cardxy=$(python3 - <<'PYEOF'
import re
xml = open('/tmp/card.xml', encoding='utf-8', errors='ignore').read()
m = re.search(r'resource-id="com\.ctmhod\.stationify:id/station_name"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', xml) or re.search(r'text="[^"]*Quran[^"]*"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', xml)
if m:
    print((int(m.group(1))+int(m.group(3)))//2, (int(m.group(2))+int(m.group(4)))//2)
PYEOF
)
echo "card tap at: $cardxy"
[ -n "$cardxy" ] && adb shell input tap $cardxy
sleep 8
shot 04b-card-tapped.png

# === v0.2.5 regression tests ===

# helper: find view center by resource-id, prints "x y"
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

# helper: print left and right bounds of first node with given resource-id
card_bounds() {
  adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || true
  adb pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1 || true
  RID="$1" python3 - <<'PYEOF'
import re, os
rid = os.environ['RID']
xml = open('/tmp/ui.xml', encoding='utf-8', errors='ignore').read()
m = re.search(r'resource-id="com\.ctmhod\.stationify:id/%s"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"' % rid, xml)
if m:
    print(m.group(1), m.group(3))
PYEOF
}

# helper: print center of first node whose text matches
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

session_state() {
  # join lines first: newer Android wraps the PlaybackState dump mid-token; spacing varies by API
  adb shell dumpsys media_session 2>/dev/null | tr '\n' ' ' | grep -oE "PlaybackState ?\{state=[0-9]+" | head -1 || true
}

# back out of any leftover overlay, then make sure the app is in the foreground
adb shell input keyevent KEYCODE_BACK
sleep 2
adb shell am start -n com.ctmhod.stationify/.MainActivity
sleep 5

# --- A) rapid play/stop taps: icon must follow the real state, no flip-flop ---
echo "--- A) rapid taps ---"
echo "session before A: $(session_state)"
# ensure playback is running: tap the station card if not playing
if [ "$(session_state)" != "state=PlaybackState {state=3" ]; then
  cardxy=$(find_xy station_name)
  echo "card at: $cardxy (tapping to start playback)"
  [ -n "$cardxy" ] && adb shell input tap $cardxy
  sleep 10
fi
echo "session before taps: $(session_state)"
adb shell dumpsys media_session > "$SHOTS/media-session.txt" 2>/dev/null || true
playxy=$(find_xy player_play_button)
echo "play button at: $playxy"
if [ -n "$playxy" ]; then
  # odd number of toggles from PLAYING with settle gaps: must end not-playing (0 NONE or 1 STOPPED)
  for i in 1 2 3 4 5; do adb shell input tap $playxy; sleep 1; done
  st=""
  for i in $(seq 1 10); do st=$(session_state); case "$st" in *state=0|*state=1) break;; esac; sleep 2; done
  shot 09a-rapid-taps.png
  echo "session after rapid taps (want state 0 or 1, not playing): $st"
  # resume playback for the next tests
  adb shell input tap $playxy
  st=""
  for i in $(seq 1 10); do st=$(session_state); case "$st" in *state=3|*state=2) sleep 3; st=$(session_state); [ "${st##*state=}" = "3" ] && break;; *) sleep 2;; esac; done
  shot 09b-resumed.png
  echo "session after resume (want state=3 PLAYING): $st"
fi

# --- B) station logo 404: must fail quietly, no toast, no stuck loading bar ---
echo "--- B) image 404 ---"
adb pull /sdcard/Android/data/com.ctmhod.stationify/files/collection/collection.json /tmp/collection.json >/dev/null 2>&1 || true
if [ -f /tmp/collection.json ]; then
  python3 - <<'PYEOF'
import json
path = '/tmp/collection.json'
data = json.load(open(path))
for st in data.get('stations', []):
    if not st.get('imageManuallySet'):
        st['remoteImageLocation'] = 'https://www.example.com/images'
json.dump(data, open(path, 'w'))
print("injected 404 image url")
PYEOF
  # stop the app first so it cannot be mid-save when the file is replaced (race -> EACCES crash)
  adb shell am force-stop com.ctmhod.stationify
  sleep 2
  adb push /tmp/collection.json /sdcard/Android/data/com.ctmhod.stationify/files/collection/collection.json || echo "WARN: could not push collection.json"
  # adb push creates the file shell/root-owned; the app then crashes on save (EACCES).
  # Hand it back to the app: FUSE rejects chown on /sdcard, so restart adbd as root and
  # chown the lower ext4 path (/data/media). wait-for-device covers the adbd restart.
  owner=$(adb shell stat -c '%u:%g' /sdcard/Android/data/com.ctmhod.stationify/files | tr -d '\r')
  adb root >/dev/null 2>&1 || true
  adb wait-for-device
  sleep 3
  adb shell chown "$owner" /data/media/0/Android/data/com.ctmhod.stationify/files/collection/collection.json || echo "WARN: could not restore collection.json ownership"
  adb shell ls -l /sdcard/Android/data/com.ctmhod.stationify/files/collection/collection.json
else
  echo "WARN: could not pull collection.json"
fi
# open Settings and tap "Update Station Images" (scrolling until visible), then confirm
adb shell am start -n com.ctmhod.stationify/.MainActivity
sleep 3
setxy=$(find_xy settings_button)
echo "settings button at: $setxy"
[ -n "$setxy" ] && adb shell input tap $setxy
sleep 4
updxy=""
for i in 1 2 3 4 5; do
  updxy=$(tap_text "Update Station Images")
  [ -n "$updxy" ] && break
  adb shell input swipe 540 1200 540 600 400
  sleep 2
done
if [ -z "$updxy" ]; then shot 10z-settings-miss.png; fi
echo "update images row at: $updxy"
[ -n "$updxy" ] && adb shell input tap $updxy
sleep 3
yesxy=$(tap_text "Update")
echo "confirm button at: $yesxy"
[ -n "$yesxy" ] && adb shell input tap $yesxy
# back home and watch the download fail quietly
sleep 2
adb shell input keyevent KEYCODE_BACK
sleep 2
adb shell am start -n com.ctmhod.stationify/.MainActivity
sleep 4
shot 10a-image-404-quiet.png
sleep 16
shot 10b-image-404-settled.png
echo "--- active downloads (want empty) ---"
adb shell run-as com.ctmhod.stationify cat shared_prefs/com.ctmhod.stationify_preferences.xml 2>/dev/null | grep -i "active_downloads" || true
echo "--- error log tail (want a Station image entry) ---"
adb shell run-as com.ctmhod.stationify cat files/stationify-error.log 2>/dev/null | tail -6 || true

# --- C) delete the playing station: playback must stop, notification must clear ---
echo "--- C) delete playing station ---"
adb shell am start -n com.ctmhod.stationify/.MainActivity
sleep 4
# section B leaves the app on Settings; back out to home, re-foregrounding if BACK exits the app
cardxy=""
for i in 1 2 3 4; do
  cardxy=$(find_xy station_name)
  [ -n "$cardxy" ] && break
  adb shell input keyevent 4
  sleep 2
  adb shell am start -n com.ctmhod.stationify/.MainActivity >/dev/null 2>&1
  sleep 3
done
echo "card at: $cardxy"
if [ -n "$cardxy" ]; then
  cy=$(echo $cardxy | cut -d' ' -f2)
  # make sure it is playing before deletion (poll up to ~60s)
  if [ "$(session_state)" != "state=PlaybackState {state=3" ]; then
    adb shell input tap $cardxy
  fi
  for i in $(seq 1 12); do
    [ "$(session_state)" = "state=PlaybackState {state=3" ] && break
    sleep 5
  done
  echo "session before delete (want state=3): $(session_state)"
  shot 11-pre-delete-playing.png
  read bx1 bx2 <<<"$(card_bounds station_card)"
  [ -z "${bx1:-}" ] && { bx1=0; bx2=804; }
  # slow partial swipe: capture the new swipe-delete look
  adb shell input swipe $((bx1 + (bx2-bx1)*3/4)) $cy $((bx1 + (bx2-bx1)/3)) $cy 3000 &
  SWIPE_BG=$!
  sleep 2
  shot 11a-swipe-delete-state.png
  wait $SWIPE_BG || true
  # wait for the card to spring fully back before the decisive swipe
  for i in $(seq 1 8); do
    back_xy=$(find_xy station_name)
    [ -n "$back_xy" ] && break
    sleep 1
  done
  sleep 2
  # decisive card-relative swipe to trigger the Remove confirm dialog (retry once)
  for attempt in 1 2; do
    adb shell input swipe $((bx1 + (bx2-bx1)*3/4)) $cy $((bx1 + (bx2-bx1)/8)) $cy 400
    sleep 3
    pre_rem=$(tap_text "Remove")
    [ -n "$pre_rem" ] && break
    echo "Remove dialog not up after swipe attempt $attempt, retrying"
    sleep 2
  done
  shot 11b-delete-confirm.png
  remxy=""
  for i in 1 2 3; do
    remxy=$(tap_text "Remove")
    [ -n "$remxy" ] && break
    sleep 2
  done
  echo "remove button at: $remxy"
  [ -n "$remxy" ] && adb shell input tap $remxy
  sleep 6
  shot 11c-after-delete.png
  echo "session after deleting playing station (want state=1 or none): $(session_state)"
  echo "notifications still posted by the app (want 0):"
  adb shell dumpsys notification 2>/dev/null > "$SHOTS/notification-dump.txt" || true
  grep -c "NotificationRecord.*pkg=com.ctmhod.stationify " "$SHOTS/notification-dump.txt" || true
  adb shell am start -n com.ctmhod.stationify/.MainActivity
  sleep 3
  shot 11d-after-delete-foreground.png
fi
echo "--- logcat: crashes (want none) ---"
adb logcat -d > "$SHOTS/logcat.txt" 2>/dev/null || true
grep -E "FATAL EXCEPTION" "$SHOTS/logcat.txt" | tail -10 || true
grep -c "com.ctmhod.stationify" "$SHOTS/logcat.txt" || true


# === rotation test ===
adb shell settings put system accelerometer_rotation 0
adb shell settings put system user_rotation 1
sleep 4
shot 05-rotated.png
adb shell settings put system user_rotation 0
adb shell settings put system accelerometer_rotation 1
sleep 3

# === bad stream URL test ===
adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || true
adb pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1 || true
coords=$(python3 - <<'PYEOF'
import re
xml = open('/tmp/ui.xml', encoding='utf-8', errors='ignore').read()
m = re.search(r'resource-id="com\.ctmhod\.stationify:id/search_box_card"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', xml)
if m:
    print((int(m.group(1))+int(m.group(3)))//2, (int(m.group(2))+int(m.group(4)))//2)
PYEOF
)
[ -n "$coords" ] && adb shell input tap $coords
sleep 2
adb shell input text "http://example.invalid/nostream"
sleep 2
adb shell input keyevent 66
sleep 8
shot 06-bad-url.png

# === offline test ===
adb shell svc wifi disable || true
adb shell svc data disable || true
sleep 2
coords=$(python3 - <<'PYEOF'
import re, subprocess
subprocess.run(['adb','shell','uiautomator','dump','/sdcard/ui.xml'], capture_output=True)
subprocess.run(['adb','pull','/sdcard/ui.xml','/tmp/ui.xml'], capture_output=True)
xml = open('/tmp/ui.xml', encoding='utf-8', errors='ignore').read()
m = re.search(r'resource-id="com\.ctmhod\.stationify:id/search_box_card"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', xml)
if m:
    print((int(m.group(1))+int(m.group(3)))//2, (int(m.group(2))+int(m.group(4)))//2)
PYEOF
)
[ -n "$coords" ] && adb shell input tap $coords
sleep 2
adb shell input text "quran"
sleep 8
shot 07-offline-search.png
adb shell svc wifi enable || true
adb shell svc data enable || true
sleep 6

# === settings screen shot ===
adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || true
adb pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1 || true
coords=$(python3 - <<'PYEOF'
import re
xml = open('/tmp/ui.xml', encoding='utf-8', errors='ignore').read()
for pat in (r'content-desc="Settings"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', r'resource-id="com\.ctmhod\.stationify:id/settings_button"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"'):
    m = re.search(pat, xml)
    if m:
        print((int(m.group(1))+int(m.group(3)))//2, (int(m.group(2))+int(m.group(4)))//2)
        break
PYEOF
)
[ -n "$coords" ] && adb shell input tap $coords
sleep 4
shot 08-settings.png
adb shell input swipe 540 1500 540 400 400
sleep 2
adb shell input swipe 540 1500 540 400 400
sleep 2
shot 08b-settings-bottom.png
adb shell input keyevent KEYCODE_BACK
sleep 2

echo "QA done"
