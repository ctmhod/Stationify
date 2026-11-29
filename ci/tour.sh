#!/usr/bin/env bash
# Full app tour on the emulator. Tolerant: a missing control is logged and skipped.
mkdir -p tour
n=0
shot() { n=$((n+1)); f=$(printf "tour/%02d-%s.png" $n "$1"); adb shell screencap -p /sdcard/s.png && adb pull /sdcard/s.png "$f" >/dev/null; echo "SHOT $f"; labels; }
dump_ui() { rm -f /tmp/u.xml; for i in 1 2 3; do adb shell uiautomator dump /sdcard/u.xml >/dev/null 2>&1 && adb pull /sdcard/u.xml /tmp/u.xml >/dev/null 2>&1 && [ -s /tmp/u.xml ] && return 0; sleep 3; done; return 1; }
labels() { dump_ui || return; python3 - <<'PY'
import re
x=open('/tmp/u.xml',encoding='utf-8',errors='ignore').read()
out=[]
for t in re.findall(r'<node[^>]*>',x):
    if 'clickable="true"' in t or 'checkable="true"' in t:
        a=[re.search(k+r'="([^"]*)"',t) for k in ('text','content-desc','resource-id')]
        s='|'.join(m.group(1).replace('com.ctmhod.stationify:id/','') for m in a if m and m.group(1))
        if s: out.append(s)
print('  CLICKABLE: '+' ; '.join(out[:30]))
PY
}
find_xy() { python3 - "$1" <<'PY'
import re,sys
l=sys.argv[1].lower(); x=open('/tmp/u.xml',encoding='utf-8',errors='ignore').read(); m=[]
for t in re.findall(r'<node[^>]*>',x):
    b=re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"',t)
    if not b: continue
    hit=[mm.group(1) for k in ('text','content-desc','resource-id') for mm in [re.search(k+r'="([^"]*)"',t)] if mm and l in mm.group(1).lower()]
    if hit:
        c='clickable="true"' in t
        m.append((0 if c else 1,len(min(hit,key=len)),(int(b.group(1))+int(b.group(3)))//2,(int(b.group(2))+int(b.group(4)))//2))
if m:
    m.sort(); print(m[0][2],m[0][3])
PY
}
tap() { dump_ui || true; xy=$(find_xy "$1"); echo "TAP '$1' -> ${xy:-NOT FOUND}"; [ -n "$xy" ] && adb shell input tap $xy; sleep ${2:-3}; [ -n "$xy" ]; }
longtap() { dump_ui || true; xy=$(find_xy "$1"); echo "LONGTAP '$1' -> ${xy:-NOT FOUND}"; [ -n "$xy" ] && adb shell input swipe $xy $xy 1200; sleep ${2:-3}; [ -n "$xy" ]; }
taps() { scrollup; scrollup; scrollup; xy=; for k in 1 2 3 4 5 6; do dump_ui || true; xy=$(find_xy "$1"); [ -n "$xy" ] && break; scrolldown; done; echo "TAPS '$1' -> ${xy:-NOT FOUND}"; [ -n "$xy" ] && adb shell input tap $xy; sleep ${2:-3}; [ -n "$xy" ]; }
back() { adb shell input keyevent 4; sleep 2; }
scrolldown() { adb shell input swipe 540 1500 540 600 400; sleep 2; }
scrollup() { adb shell input swipe 540 600 540 1500 400; sleep 2; }
relaunch() { adb shell am force-stop com.ctmhod.stationify; sleep 2; adb shell am start -n com.ctmhod.stationify/.MainActivity >/dev/null; sleep 9; }

adb wait-for-device
for i in $(seq 1 60); do [ "$(adb shell getprop sys.boot_completed | tr -d '\r')" = 1 ] && break; sleep 5; done
sleep 8
adb shell input keyevent 82 || true
adb install -r "$1"
adb shell pm grant com.ctmhod.stationify android.permission.POST_NOTIFICATIONS 2>/dev/null || true
adb shell am force-stop com.ctmhod.stationify; sleep 2
splashframes() { adb shell am force-stop com.ctmhod.stationify; sleep 2
  adb shell "am start -n com.ctmhod.stationify/.MainActivity >/dev/null; for i in 1 2 3 4 5 6; do screencap -p /sdcard/f\$i.png; done"
  for i in 1 2 3 4 5 6; do n=$((n+1)); adb pull /sdcard/f$i.png "tour/$(printf %02d $n)-splash-$1-f$i.png" >/dev/null; done; sleep 8; }
splashframes light
adb shell cmd uimode night yes; sleep 2
splashframes dark
adb shell cmd uimode night no; sleep 2
[ -n "$SPLASH_ONLY" ] && exit 0
relaunch
adb logcat -d -b crash | head -60 > tour/crash.txt; cat tour/crash.txt
shot home-empty
# ---------- search ----------
tap search_box_card 2
shot search-focused
adb shell input text "quran"; sleep 8
shot search-results-keyboard
back
shot search-results
# ---------- settings tour ----------
tap settings_button 3
shot settings-top
taps "App Theme" 2; shot settings-app-theme-dialog; back
taps "Resume on start" 2; shot settings-resume-on; taps "Resume on start" 2; shot settings-resume-off
taps "Keep the station" 2; shot settings-keep-alive-off; taps "Keep the station" 2; shot settings-keep-alive-on
taps "Update Station Images" 2; shot settings-update-images-dialog; back
taps "Export M3U" 3; shot settings-export-m3u; back
taps "Edit Streaming Links" 2; shot settings-edit-links-toggled; taps "Edit Streaming Links" 2
scrolldown; scrolldown; scrolldown; shot settings-bottom
taps "App Version" 2; shot settings-app-version
taps "Report Issue" 6; shot settings-report-issue; back; sleep 2
dump_ui; grep -q "stationify" /tmp/u.xml || relaunch
taps "Contact" 5; shot settings-contact; back
relaunch
tap settings_button 3
taps "Check for updates" 10; shot settings-check-for-updates-result
back; back; sleep 2
# ---------- play ----------
relaunch
tap search_box_card 2; adb shell input text "quran"; sleep 8; back; sleep 2
shot results-again
tap station_name 6; shot battery-prompt
tap "Allow" 8; shot playing
# ---------- player sheet ----------
tap player_station_name 3; shot player-expanded
tap sheet_streaming_link_headline 2; shot player-copy-link
tap sleep_timer_start_button 3; shot player-sleep-timer-started
tap sleep_timer_cancel_button 2; shot player-sleep-timer-cancelled
tap sheet_previous_metadata_button 2; shot player-prev-metadata
tap sheet_next_metadata_button 2; shot player-next-metadata
back; sleep 2; shot player-collapsed
tap player_play_button 3; shot player-stopped
tap player_play_button 6; shot player-playing-again
# ---------- keep-alive behaviour ----------
echo "KA before: $(adb shell dumpsys media_session | grep -m3 -E 'state=PlaybackState' | head -2)"
adb shell svc wifi disable; adb shell svc data disable; sleep 25
echo "KA offline: $(adb shell dumpsys media_session | grep -m3 -E 'state=PlaybackState' | head -2)"
shot keepalive-offline
adb shell svc wifi enable; adb shell svc data enable; sleep 60
echo "KA after reconnect: $(adb shell dumpsys media_session | grep -m3 -E 'state=PlaybackState' | head -2)"
adb logcat -d | grep -i "Stream stalled" | tail -3
shot keepalive-recovered
# ---------- station list and editing ----------
shot station-list
tap settings_button 3
taps "Edit Stations" 2; shot settings-edit-stations-on
back; sleep 2
longtap station_card 3; shot station-edit-view
if tap place_on_home_screen_button 3; then shot station-place-on-home; back; sleep 2; fi
tap cancel_button 2 || true
shot station-edit-closed
# swipe left to delete
adb shell input swipe 900 450 100 450 300; sleep 3; shot station-swipe-delete
tap "Cancel" 2 || true
shot station-after-swipe
tap station_card 4; shot station-tap-toggles-playback
# ---------- dark ----------
adb shell cmd uimode night yes; sleep 3
shot dark-station-list
tap player_station_name 3; shot dark-player-expanded; back; sleep 2
tap settings_button 3; shot dark-settings
tap "App Theme" 2; shot dark-settings-theme-dialog; back; back; sleep 2
adb shell cmd uimode night no; sleep 3
# ---------- landscape ----------
relaunch
adb shell settings put system accelerometer_rotation 0; adb shell settings put system user_rotation 1; sleep 3
shot landscape-list
tap settings_button 3; shot landscape-settings; back
adb shell settings put system user_rotation 0; sleep 2
# ---------- offline ----------
adb shell svc wifi disable; adb shell svc data disable; sleep 3
relaunch
tap search_box_card 2; adb shell input text "radio"; sleep 8; shot offline-search; back
adb shell svc wifi enable; adb shell svc data enable
echo TOUR DONE
