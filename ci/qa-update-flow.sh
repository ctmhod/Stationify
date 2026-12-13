#!/usr/bin/env bash
# Update-flow QA. Phase 1 runs on the installed current build ("latest version" case).
# Phase 2 runs after reinstalling a 0.0.1 build ("update available" case).
set -e
mkdir -p shots
shot() { adb shell screencap -p /sdcard/shot.png && adb pull /sdcard/shot.png "shots/$1" >/dev/null; echo "saved shots/$1"; }
dump_ui() {
  rm -f /tmp/uiu.xml
  for i in 1 2 3 4 5; do
    adb shell uiautomator dump /sdcard/uiu.xml >/dev/null 2>&1 && adb pull /sdcard/uiu.xml /tmp/uiu.xml >/dev/null 2>&1 && [ -s /tmp/uiu.xml ] && return 0
    sleep 4
  done
  return 1
}
tap_text() {
  dump_ui || echo "WARN: uiautomator dump failed"
  coords=$(python3 - "$1" <<'PYEOF'
import re, sys, os
label = sys.argv[1].lower()
if not os.path.exists('/tmp/uiu.xml'):
    raise SystemExit
xml = open('/tmp/uiu.xml', encoding='utf-8', errors='ignore').read()
matches = []
for tag in re.findall(r'<node[^>]*>', xml):
    bm = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', tag)
    if not bm:
        continue
    texts = []
    for attr in ('text', 'content-desc', 'resource-id'):
        am = re.search(attr + r'="([^"]*)"', tag)
        if am:
            texts.append(am.group(1))
    hit = [t for t in texts if label in t.lower()]
    if hit:
        clickable = 'clickable="true"' in tag
        cx = (int(bm.group(1))+int(bm.group(3)))//2
        cy = (int(bm.group(2))+int(bm.group(4)))//2
        matches.append((0 if clickable else 1, len(min(hit, key=len)), cx, cy))
if matches:
    matches.sort()
    print(matches[0][2], matches[0][3])
PYEOF
)
  echo "tap '$1' at $coords"
  if [ -n "$coords" ]; then adb shell input tap $coords; else echo "WARN: '$1' not found"; return 1; fi
  return 0
}

# settle after a possible reboot, then retry the first service call until the activity manager answers
adb wait-for-device
for i in $(seq 1 60); do
  if [ "$(adb shell getprop sys.boot_completed | tr -d '\r')" = "1" ]; then break; fi
  sleep 5
done
sleep 10
for i in $(seq 1 12); do
  if adb shell am force-stop com.ctmhod.stationify; then break; fi
  sleep 5
done
adb shell monkey -p com.ctmhod.stationify -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
sleep 8
tap_text "Settings"
sleep 4
shot 10-settings.png
# "Check for updates" sits at the bottom of the settings list - scroll until it is visible
found=""
for i in $(seq 1 8); do
  if dump_ui && grep -qi "Check for updates" /tmp/uiu.xml; then found=1; break; fi
  adb shell input swipe 540 1500 540 600 400
  sleep 2
done
[ -z "$found" ] && echo "WARN: 'Check for updates' never became visible"
tap_text "Check for updates"
sleep 10
shot "11-$1.png"
if [ "$1" = "update-available" ]; then
  # the update now lives in the app cache: cache/updates (debug build, so run-as works)
  list_updates() { adb shell "run-as com.ctmhod.stationify ls -la cache/updates 2>&1" | tr -d '\r'; }
  # cancel-then-retry: Download, cancel with Back (on CI the download finishes at once), check again: must reuse the file, show one screen, no second copy
  # the update check can fail on flaky CI networking ("Update check failed" dialog) - retry once
  if ! tap_text "Download"; then
    tap_text "OK" || adb shell input keyevent 4
    sleep 3
    tap_text "Check for updates"
    sleep 10
    shot "11c-$1-retry.png"
    tap_text "Download"
  fi
  for i in $(seq 1 20); do
    if dump_ui && grep -qi "Open Settings" /tmp/uiu.xml; then break; fi
    sleep 3
  done
  shot 12a-update-progress-before-cancel.png
  echo "== updates dir after first download =="; list_updates
  adb shell input keyevent 4
  sleep 3
  tap_text "Check for updates"
  sleep 8
  shot 12b-update-available-again.png
  echo "== updates dir after check again (expect one apk, no .part) =="; list_updates
  shot 12-update-progress.png
  for i in $(seq 1 20); do
    if dump_ui && grep -qi "Do you want to install\|>Install<\|install other apps\|Open Settings" /tmp/uiu.xml; then break; fi
    sleep 5
  done
  shot 13-update-install-prompt.png
  echo "== updates dir after retry =="; list_updates
  tap_text "Open Settings" || true
  sleep 3
  shot 14-update-unknown-sources.png
  # allow the permission and go back: the installer must start directly, exactly once
  tap_text "Allow from this source" || true
  sleep 2
  adb shell input keyevent 4
  sleep 6
  shot 15-after-permission-installer.png
  dump_ui || true
  echo "installer screens on top: $(grep -ci 'Do you want to install\|packageinstaller' /tmp/uiu.xml || true)"
  echo "== updates dir at end =="; list_updates
fi
