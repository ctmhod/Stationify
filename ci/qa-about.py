#!/usr/bin/env python3
"""Stationify About QA: the six rows in his order, no Error log without developer options,
Share the app opens the system share sheet, Privacy policy opens the policy text."""
import subprocess, sys, re, time, os
import xml.etree.ElementTree as ET

OUT = 'shots'
os.makedirs(OUT, exist_ok=True)
RES = open(f'{OUT}/results.txt', 'w')
PKG = 'com.ctmhod.stationify'
APK = sys.argv[1]
ROWS = ['Check for updates', 'Source code', 'Report an issue', 'Contact developer', 'Share the app', 'Privacy policy']


def log(msg):
    print(msg, flush=True); RES.write(msg + '\n'); RES.flush()


def sh(*a, t=90):
    try:
        return subprocess.run(['adb', *a], capture_output=True, timeout=t).stdout
    except Exception:
        return b''


def dump():
    for _ in range(3):
        sh('shell', 'uiautomator', 'dump', '/sdcard/u.xml')
        raw = sh('exec-out', 'cat', '/sdcard/u.xml').decode('utf-8', 'ignore')
        i = raw.find('<?xml')
        if i >= 0:
            try:
                return ET.fromstring(raw[i:])
            except Exception:
                pass
        time.sleep(1)
    return None


def nodes(root):
    return list(root.iter('node')) if root is not None else []


def center(b):
    l, t, r, bo = map(int, re.findall(r'-?\d+', b))
    return (l + r) // 2, (t + bo) // 2


def find_text(root, txt):
    for n in nodes(root):
        if txt in (n.get('text') or ''):
            return n
    return None


def find_id(root, rid):
    for n in nodes(root):
        if rid in (n.get('resource-id') or ''):
            return n
    return None


def screen():
    m = re.search(r'(\d+)x(\d+)', sh('shell', 'wm', 'size').decode())
    return (int(m.group(1)), int(m.group(2))) if m else (1080, 1920)


def scroll_down():
    w, h = screen()
    sh('shell', 'input', 'swipe', str(w // 2), str(int(h * 0.8)), str(w // 2), str(int(h * 0.25)), '300')
    time.sleep(1)


def shot(name):
    sh('shell', 'screencap', '-p', '/sdcard/s.png')
    sh('pull', '/sdcard/s.png', f'{OUT}/{name}.png')
    log(f'shot {name}')


def has(txt, scrolls=0):
    for i in range(scrolls + 1):
        if find_text(dump(), txt) is not None:
            log(f'PASS has {txt}'); return True
        if i < scrolls:
            scroll_down()
    log(f'FAIL missing {txt}'); return False


def tap_text(txt, scrolls=10):
    for i in range(scrolls + 1):
        n = find_text(dump(), txt)
        if n is not None:
            x, y = center(n.get('bounds'))
            sh('shell', 'input', 'tap', str(x), str(y)); log(f'tapped {txt}'); return True
        if i < scrolls:
            scroll_down()
    log(f'FAIL cannot tap {txt}'); return False


def order(labels):
    root = dump()
    pos = {}
    for n in nodes(root):
        s = n.get('text') or ''
        for L in labels:
            if L in s and L not in pos:
                pos[L] = center(n.get('bounds'))[1]
    for L in labels:
        log(f'  {L}: y={pos.get(L, "MISSING")}')
    ys = [pos[L] for L in labels if L in pos]
    log('ORDER ' + ('PASS' if len(ys) == len(labels) and ys == sorted(ys) else 'FAIL'))


sh('wait-for-device')
out = sh('install', '-r', APK).decode()
log('install: ' + (out.strip().splitlines()[-1] if out.strip() else 'no output'))
sh('shell', 'am', 'force-stop', PKG)
time.sleep(1)
sh('shell', 'am', 'start', '-n', f'{PKG}/.MainActivity')
time.sleep(10)
shot('01-home')

btn = find_id(dump(), 'settings_button')
if btn is None:
    log('FAIL settings button not found')
else:
    x, y = center(btn.get('bounds'))
    sh('shell', 'input', 'tap', str(x), str(y))
    time.sleep(4)
    shot('02-settings')
    for _ in range(8):
        scroll_down()
    shot('03-about')
    for row in ROWS:
        has(row, scrolls=3)
    order(ROWS)
    log('PASS no Error log row' if find_text(dump(), 'Error log') is None else 'FAIL Error log row present without developer options')
    tap_text('Privacy policy')
    time.sleep(2)
    shot('04-privacy')
    has('Stationify collects nothing about you')
    tap_text('Close')
    time.sleep(1)
    tap_text('Share the app')
    time.sleep(3)
    shot('05-share')
    foc = sh('shell', 'dumpsys', 'activity', 'activities').decode()
    log('PASS share sheet opened' if re.search(r'ChooserActivity|ResolverActivity|IntentResolver', foc) else 'FAIL share sheet did not open')
log('DONE')
