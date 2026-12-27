"""Parcourt l'appli sur l'émulateur : installe, touche par libellé, photographie."""
import re, subprocess, sys, time, os
O = '/tmp/out/ecrans'; os.makedirs(O, exist_ok=True); N = [0]
def sh(*a, t=90): return subprocess.run(['adb', *a], capture_output=True, timeout=t)
def shot(n):
    time.sleep(1.2); N[0] += 1
    open(f'{O}/{N[0]:02d}_{n}.png', 'wb').write(sh('exec-out', 'screencap', '-p').stdout)
def nodes():
    for _ in range(3):
        sh('shell', 'rm', '-f', '/sdcard/u.xml'); d = sh('shell', 'uiautomator', 'dump', '/sdcard/u.xml'); x = sh('exec-out', 'cat', '/sdcard/u.xml').stdout.decode(errors='ignore')
        r = [((m[1] or '') + '|' + (m[0] or ''), tuple(map(int, m[2:]))) for m in re.findall(r'<node[^>]*? text="([^"]*)"[^>]*?content-desc="([^"]*)"[^>]*?bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', x)]
        if r: return r
        print('dump', d.stdout[-160:], d.stderr[-160:], len(x), flush=True)
        time.sleep(2)
    return []
def tap(txt, last=False, wait=1.5):
    c = [(k, b) for k, b in nodes() if txt.lower() in k.lower() and b[3] > b[1]]
    if not c: print('ABSENT', txt, flush=True); return False
    c.sort(key=lambda q: (q[1][2]-q[1][0])*(q[1][3]-q[1][1])); k, b = c[-1] if last else c[0]
    sh('shell', 'input', 'tap', str((b[0]+b[2])//2), str((b[1]+b[3])//2)); print('ok', txt, flush=True); time.sleep(wait); return True
def xy(x, y, w=1.5): sh('shell', 'input', 'tap', str(x), str(y)); time.sleep(w)
def tab(i): xy(108 + 216 * i, 2225, 2)
def swipe(dy=1100): sh('shell', 'input', 'swipe', '540', '1750', '540', str(1750-dy), '450'); time.sleep(1)
def back(): sh('shell', 'input', 'keyevent', '4'); time.sleep(1.2)
print(sh('install', '-r', '/tmp/universel.apk', t=300).stdout[-200:])
P = 'fr.contu.ventoux_ride'
for p in ('ACCESS_FINE_LOCATION', 'ACCESS_COARSE_LOCATION'): sh('shell', 'pm', 'grant', P, 'android.permission.' + p)
sh('shell', 'settings', 'put', 'global', 'hide_error_dialogs', '1'); time.sleep(25); tap('Wait')
sh('emu', 'geo', 'fix', '5.1805', '44.1246')
sh('logcat', '-c'); sh('shell', 'am', 'start', '-n', P + '/.MainActivity'); time.sleep(14); shot('premier_lancement')
exec(open('tool/parcours.py').read())
open(f'{O}/logcat.txt', 'wb').write(b'\n'.join(l for l in sh('logcat', '-d').stdout.splitlines() if b'flutter' in l.lower() or b'itineraire' in l or b'mbgl' in l.lower() or b'maplibre' in l.lower() or b'AndroidRuntime' in l or b'FATAL' in l))
