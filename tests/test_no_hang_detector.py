#!/usr/bin/env python3
"""The hang detector is gone (v31, 24.12.2026). Marko: "please remove this checking of responding of DaVinci Resolve
completely. I do not need it at all."

    python3 tests/test_no_hang_detector.py                 the source (runs in the workflow)
    python3 tests/test_no_hang_detector.py --installed     the source and the app in /Applications
    python3 tests/test_no_hang_detector.py --live [120]    also the running app, Resolve open: reads only, touches nothing
"""
import json
import os
import re
import subprocess
import sys
import time
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP = '/Applications/DaVinci Resolve Assistant (Mantra).app'
CONFIG = os.path.expanduser('~/.config/')
NOTE, LOG = CONFIG + 'resolve-hang.json', CONFIG + 'resolve-router.log'
GONE = re.compile(rb'hang_watch|hang_restart|hang-watch|resolve-hang|HangModule|HangNote|HangView|hang\.(state|read|restarting)'
                  rb'|stopped responding|RESTART DAVINCI|hang detector\'s', re.I)
bad = []


def check(ok, what):
    print(('ok    ' if ok else 'FAIL  ') + what)
    if not ok:
        bad.append(what)


def traces(top):
    found = []
    for d, dirs, files in os.walk(top):
        dirs[:] = [x for x in dirs if x != '__pycache__']
        for f in files:
            p = os.path.join(d, f)
            if os.path.abspath(p) == os.path.abspath(__file__):
                continue
            m = GONE.search(f.encode()) or GONE.search(open(p, 'rb').read())
            if m:
                found.append('%s (%s)' % (os.path.relpath(p, top), m.group().decode()))
    return found


def version():
    return int(re.search(r'^let VERSION = (\d+)', open(ROOT + '/app/Common.swift').read(), re.M).group(1))


def get(path, data=None):
    try:
        port = json.load(open(CONFIG + 'mantra-ports.json'))['resolve']['port']
    except Exception:                                            # noqa: BLE001
        port = 8940
    req = urllib.request.Request('http://127.0.0.1:%d%s' % (port, path), headers={'Content-Type': 'application/json'},
                                 data=json.dumps(data).encode() if data else None)
    return json.load(urllib.request.urlopen(req, timeout=40))


def stamp():
    return os.stat(NOTE).st_mtime if os.path.exists(NOTE) else None


for part in ('app', 'scripts', 'tests', '.github'):
    t = traces(os.path.join(ROOT, part))
    check(not t, 'no trace in %s/ %s' % (part, ', '.join(t)))
main = open(ROOT + '/app/Main.swift').read()
check(re.search(r'didTerminateApplicationNotification.*?if resolveApp\(\) != nil \{ return \}\s*NSApp\.terminate\(nil\)', main, re.S),
      'the app still quits with Resolve')

if '--installed' in sys.argv or '--live' in sys.argv:
    t = traces(APP)
    check(not t, 'no trace in the installed app ' + ', '.join(t))
    v = subprocess.run(['defaults', 'read', APP + '/Contents/Info.plist', 'CFBundleShortVersionString'],
                       capture_output=True, text=True).stdout.strip()
    check(v == str(version()) and int(v) >= 31, 'installed version %s, source %d' % (v, version()))
    check(not os.path.exists(NOTE), 'no resolve-hang.json')

if '--live' in sys.argv:
    n = sys.argv[-1]
    seconds = int(n) if n.isdigit() else 120
    size, before = os.path.getsize(LOG), stamp()
    ps = subprocess.run(['ps', '-axo', 'command'], capture_output=True, text=True).stdout
    check(APP + '/Contents/Resources/scripts/resolve_router.py' in ps, 'the installed router runs')
    time.sleep(seconds)
    with open(LOG, 'rb') as f:
        f.seek(size if os.path.getsize(LOG) >= size else 0)      # smaller: the log was rolled over meanwhile
        new = f.read()
    check(b'hang' not in new.lower(), 'no hang line in the router log in %d s (%d new bytes)' % (seconds, len(new)))
    check(stamp() == before, 'nobody wrote resolve-hang.json')
    try:
        a = get('/run', {'who': 'test', 'code': 'result = resolve.GetCurrentPage()', 'timeout': 10})
    except Exception as e:                                       # noqa: BLE001
        a = {'error': str(e)}
    check(a.get('ok') and a.get('result'), 'the router answers a read-only call: %s' % (a.get('result') or a.get('error')))

sys.exit(1 if bad else 0)
