import subprocess, sys, re, time, os
import xml.etree.ElementTree as ET

OUT = 'shots'
os.makedirs(OUT, exist_ok=True)
RES = open(f'{OUT}/results.txt', 'w')


def log(msg):
    print(msg, flush=True); RES.write(msg + '\n'); RES.flush()


def sh(*a, t=120):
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


def screen():
    m = re.search(r'(\d+)x(\d+)', sh('shell', 'wm', 'size').decode())
    return (int(m.group(1)), int(m.group(2))) if m else (1080, 1920)


def scroll_down(frac=0.8, frac2=0.3):
    w, h = screen()
    sh('shell', 'input', 'swipe', str(w // 2), str(int(h * frac)), str(w // 2), str(int(h * frac2)), '300')
    time.sleep(1)


def shot(name):
    sh('shell', 'screencap', '-p', '/sdcard/s.png')
    sh('pull', '/sdcard/s.png', f'{OUT}/{name}.png')
    mean = luminance(f'{OUT}/{name}.png')
    log(f'shot {name} mean-luminance={mean}')
    return mean


def luminance(path):
    """Mean luminance 0-255 of the screenshot, via a PPM conversion by ffmpeg if available."""
    try:
        r = subprocess.run(['ffmpeg', '-v', 'quiet', '-i', path, '-vf', 'scale=1:1', '-f', 'rawvideo',
                            '-pix_fmt', 'gray', '-'], capture_output=True, timeout=60)
        if r.stdout:
            return r.stdout[0]
    except Exception:
        pass
    return -1


def find_exact(root, txt):
    for n in nodes(root):
        if (n.get('text') or '').strip() == txt:
            return n
    return None


def tap_text(txt, scrolls=0):
    for i in range(scrolls + 1):
        root = dump()
        n = find_exact(root, txt) or find_text(root, txt)
        if n is not None:
            x, y = center(n.get('bounds'))
            sh('shell', 'input', 'tap', str(x), str(y)); log(f'tapped {txt}'); return True
        if i < scrolls:
            scroll_down()
    log(f'FAIL cannot tap {txt}'); return False


def has(txt, scrolls=0):
    for i in range(scrolls + 1):
        if find_text(dump(), txt) is not None:
            log(f'PASS has {txt}'); return True
        if i < scrolls:
            scroll_down()
    log(f'FAIL missing {txt}'); return False

PKG = 'com.ctmhod.stationify'
APK = sys.argv[1]

def open_settings():
    sh('shell', 'am', 'force-stop', PKG); time.sleep(1)
    sh('shell', 'am', 'start', '-n', f'{PKG}/.MainActivity'); time.sleep(10)
    for n in nodes(dump()):
        if 'settings_button' in (n.get('resource-id') or ''):
            x, y = center(n.get('bounds'))
            sh('shell', 'input', 'tap', str(x), str(y)); time.sleep(4); return True
    log('FAIL settings button')
    return False


def leave_settings():
    sh('shell', 'input', 'keyevent', '4'); time.sleep(3)

def set_theme(label):
    if not open_settings():
        return False
    if not tap_text('App Theme', scrolls=3):
        return False
    time.sleep(2)
    if not tap_text(label):
        return False
    time.sleep(3)
    return True


def capture(prefix):
    leave_settings()
    sh('shell', 'am', 'force-stop', PKG); time.sleep(1)
    sh('shell', 'am', 'start', '-n', f'{PKG}/.MainActivity'); time.sleep(11)
    shot(f'{prefix}-1-main')
    open_settings(); time.sleep(2)
    shot(f'{prefix}-2-settings')
    for _ in range(4):
        scroll_down()
    shot(f'{prefix}-3-about')


sh('wait-for-device')
sh('shell', 'wm', 'size', '720x1560') if '29' == '33' else None
sh('shell', 'wm', 'density', '320') if '29' == '33' else None
out = sh('install', '-r', APK).decode()
log('install: ' + (out.strip().splitlines()[-1] if out.strip() else 'no output'))
for label, prefix in (('Light', 'light'), ('Dark', 'dark')):
    log(f'--- setting {label}')
    set_theme(label)
    capture(prefix)
log('DONE')
