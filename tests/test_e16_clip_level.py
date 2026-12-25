#!/usr/bin/env python3
"""The E16's 16 knobs set the level of the clip under the playhead on tracks 1 to 16: the running app against the running Resolve.

No hand: this test makes its own MIDI sources, "OXI E16 Test" and "OXI E16 Test 2", which the app takes up like any E16
source that appears later, and plays turns into them in the Remote Mode format (E16Message.step: control 1 = knob 1, 1 = one
step up, 127 = one step down). It presses the app's own E16 switch, reads the levels back through the router, works only in
the project TEST_EK1_E16 (16 audio tracks), and puts back the project, page and playhead that were there. IT SWITCHES THE OPEN
PROJECT: it does not start when somebody touched the Mac in the last two minutes (--now: he said yes).
    test_e16_clip_level.py --knobs    the 14 level knobs, two knobs at once, missing tracks, the times (about a minute)
    test_e16_clip_level.py            everything of knob 1: pages, playing, stops, sources
    test_e16_clip_level.py --hold     only: two pictures of the E16 through the Nothing Phone: 16 tracks, 6 tracks"""
import json
import os
import re
import statistics
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request

import mido

APP, PROJECT, ME = 'DaVinci Resolve Assistant', 'TEST_EK1_E16', 'EK2-test'
OWNER = os.path.expanduser('~/.config/mantra-e16-owner.json')
INTENT = os.path.expanduser('~/.config/resolve-e16-intent.json')
COPY = 'EK2 knob 1 test'
# the field from above, screen on top: the audio track of each place; the E16's control number runs along the rows (1 ... 16)
FIELD = [[1, 5, 9, 13], [2, 6, 10, 14], [3, 7, 11, 15], [4, 8, 12, 16]]
fails = []


def run(code, timeout=20, wait=30):
    """code in Resolve, through the router; tried again while the router says busy"""
    end = time.time() + wait
    while True:
        req = urllib.request.Request('http://127.0.0.1:8940/run', json.dumps({'who': ME, 'code': code, 'timeout': timeout}).encode())
        try:
            with urllib.request.urlopen(req, timeout=700) as r:
                return json.load(r)['result']
        except urllib.error.HTTPError as e:
            body = json.load(e)
            if e.code not in (503, 504) or time.time() > end:
                raise RuntimeError('%s %s' % (e.code, body.get('error')))
            time.sleep(0.05)


def sh(*a):
    return subprocess.run(a, capture_output=True, text=True).stdout.strip()


def check(name, ok, seen=''):
    print(('PASS  ' if ok else 'FAIL  ') + name + ('   ' + str(seen) if seen != '' else ''), flush=True)
    if not ok:
        fails.append(name)


LEVELS = '''
t = project.GetCurrentTimeline()
result = {str(n): [round(c.GetProperties()["AudioVolume"], 3) for c in t.GetItemListInTrack("audio", n)] for n in range(1, t.GetTrackCount("audio") + 1)}
result["selected"] = len(t.GetSelectedClips() or [])
result["tc"] = t.GetCurrentTimecode()
'''


def park(page, tc, level=-20.0):
    run('import time\nt = project.GetCurrentTimeline()\nresolve.OpenPage(%r)\n'
        'for _ in range(40):                                    # right after a page change Resolve does not take it at once\n'
        '  t.SetCurrentTimecode(%r); time.sleep(0.1)\n  if t.GetCurrentTimecode() == %r: break\n'
        'for n in range(1, t.GetTrackCount("audio") + 1):\n  for c in t.GetItemListInTrack("audio", n): c.SetProperties({"AudioVolume": %r})\nresult = 1' % (page, tc, tc, level))
    time.sleep(0.7)                                            # the page is drawn, the app has looked again
    now = run(LEVELS)
    assert now['tc'] == tc, 'parked at %s, not at %s' % (now['tc'], tc)
    return now


def held():
    try:
        return json.load(open(OWNER))['owner'] == APP
    except (OSError, ValueError, KeyError):
        return False


def switch(on):
    if held() != on:
        sh('macro', 'ax-press', APP, 'E16')
    end = time.time() + 5
    while held() != on and time.time() < end:
        time.sleep(0.1)
    return held() == on


def play():
    sh('macro', 'ax-menu', 'Resolve', 'Playback > Play Forward')


def stop():
    sh('macro', 'ax-menu', 'Resolve', 'Playback > Stop')


def turns(port, n, step=1, gap=0.025, channel=0, knob=1):
    for _ in range(n):
        port.send(mido.Message('control_change', channel=channel, control=knob, value=step & 0x7F))
        time.sleep(gap)


def until(first, want, secs, track=1):
    """seconds until this clip of the track has the level wanted, or None"""
    t = time.time()
    while time.time() - t < secs:
        now = run(LEVELS)
        if abs(now[str(track)][first] - want) < 0.005:
            return round(time.time() - t, 2)
        time.sleep(0.05)
    return None


def changed(a, b):
    return {(n, i): round(y - x, 3) for n in a if n.isdigit() for i, (x, y) in enumerate(zip(a[n], b[n])) if x != y}


class Blocked(threading.Thread):
    """when playback began: the start of the call (the app's look, five a second) that Resolve did not answer"""
    def __init__(self):
        super().__init__(daemon=True)
        self.at, self.on = None, True
        self.start()

    def run(self):
        while self.on and not self.at:
            with urllib.request.urlopen('http://127.0.0.1:8940/status', timeout=5) as r:
                j = json.load(r)['running']
            if j and time.time() - j['started'] > 1:
                self.at = j['started']
            time.sleep(0.05)


def frames(tc):
    h, m, s, f = [int(x) for x in tc.split(':')]
    return ((h * 60 + m) * 60 + s) * 25 + f


def playing_on_edit(port, secs, inside, where):
    """Resolve answers nothing while it plays here. The real moment of Stop = the start of playback + the frames played (the
    menu press takes seconds to come back); the moment of the set = the time of the app's INTENT file. Both to about 0.2 s."""
    a = park('edit', inside)
    mark = os.path.getmtime(INTENT) if os.path.exists(INTENT) else 0
    blocked = Blocked()
    play()
    time.sleep(secs)
    turns(port, 20)
    time.sleep(0.5)
    still = (os.path.getmtime(INTENT) if os.path.exists(INTENT) else 0) == mark
    stop()
    b, end = run(LEVELS), time.time() + 8
    while not changed(a, b) and time.time() < end:
        time.sleep(0.1)
        b = run(LEVELS)
    time.sleep(0.5)
    b = run(LEVELS)
    blocked.on = False
    f = frames(b['tc'])
    here = next(i for i, (x, y) in enumerate(where) if x <= f < y)
    check('playing on edit %d s: nothing is set while it plays' % secs, still and blocked.at is not None and f > frames(a['tc']), '%s to %s' % (a['tc'], b['tc']))
    took = os.path.getmtime(INTENT) - (blocked.at + (f - frames(a['tc'])) / 25) if blocked.at else 99
    check('  all 20 are there within 3 s after Stop, on the clip under the playhead', took <= 3 and changed(a, b) == {('1', here): 2.0},
          '%s, %.1f s after Stop' % (changed(a, b), took))
    check('  the selection is the same', a['selected'] == b['selected'], (a['selected'], b['selected']))


def worst_stop(start):
    """The router's probe gives up 13 s after playback began and rests a moment: here playback runs out at the end of the
    timeline 13.4 s in, inside that rest. How long until Resolve is reached again?"""
    a = park('edit', start)
    blocked = Blocked()
    play()
    end = time.time() + 25
    while blocked.at is None and time.time() < end:
        time.sleep(0.05)
    ready = None
    while ready is None and time.time() < end:
        with urllib.request.urlopen('http://127.0.0.1:8940/status', timeout=5) as r:
            j = json.load(r)
        ready = j['since'] if j['state'] == 'ready' and blocked.at and j['since'] > blocked.at else None
        time.sleep(0.05)
    blocked.on = False
    if ready is None:
        stop()
    b = run(LEVELS)
    took = ready - (blocked.at + (frames(b['tc']) - frames(a['tc'])) / 25) if ready else 99
    check('the worst moment to stop: Resolve is reached again within 3 s', took <= 3, '%.1f s after the end, %s to %s' % (took, a['tc'], b['tc']))


def places(port, page, tc, playing=False):
    """each of the 14 level knobs by itself: 5 steps change only the track of the table; gives the seconds from the last turn"""
    a = park(page, tc)
    have, took, wrong = len([k for k in a if k.isdigit()]), [], []
    if playing:
        play()
        time.sleep(1)
    for r in range(4):
        for c in range(4):
            track = FIELD[r][c]
            if track in (12, 16):                              # knob 15 is the pages (a turn would switch his page), knob 16 the playback
                continue
            before = run(LEVELS)
            turns(port, 5, knob=r * 4 + c + 1)
            if track <= have:
                s = until(0, before[str(track)][0] + 0.5, 2, track)
                took.append(2 if s is None else s)
            else:
                time.sleep(0.4)
            seen, want = changed(before, run(LEVELS)), {(str(track), 0): 0.5} if track <= have else {}
            if seen != want:
                wrong.append((r + 1, c + 1, seen))
    b = run(LEVELS)
    if playing:
        stop()
    check('%s %s, %d tracks: each of the 14 level knobs changes only its own track' % ('playing on' if playing else 'parked on', page, have),
          not wrong and (not playing or a['tc'] != b['tc']), wrong or '')
    print('      last turn to level: median %.2f s, longest %.2f s' % (statistics.median(took), max(took)), flush=True)
    check('  the selection is the same', a['selected'] == b['selected'], (a['selected'], b['selected']))


ONE_CALL = """import statistics, sys, time
src = compile(open(%r).read(), 'e16_clip.py', 'exec')
sys.argv, t = ['x', '', '0', '0', '0'], []
for _ in range(40):
    x = time.time(); exec(src, {'project': project, 'result': None}); t.append((time.time() - x) * 1000)
result = [round(statistics.median(t), 1), round(max(t), 1)]"""


def sixteen(port, inside):
    script = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'scripts', 'e16_clip.py')
    park('fairlight', inside)
    print('one call for 16 levels, parked: median and longest ms', run(ONE_CALL % script), flush=True)
    for page in ('fairlight', 'edit'):
        places(port, page, inside)
    places(port, 'fairlight', inside, playing=True)
    a = park('fairlight', inside)
    for _ in range(20):                                        # track 1 up, track 6 down, in turn
        turns(port, 1, knob=1, gap=0.01)
        turns(port, 1, step=-1, knob=6, gap=0.015)
    time.sleep(0.6)
    b = run(LEVELS)
    check('two knobs at once: both land', changed(a, b) == {('1', 0): 2.0, ('6', 0): -2.0}, changed(a, b))
    left = run('t = project.GetCurrentTimeline()\nwhile t.GetTrackCount("audio") > 6 and t.DeleteTrack("audio", t.GetTrackCount("audio")): pass\n'
               'result = t.GetTrackCount("audio")')
    check('the copy has 6 tracks now', left == 6, left)
    time.sleep(1.2)
    places(port, 'fairlight', inside)


def picture(name):
    p = subprocess.run(['adb', '-s', '100.67.149.40:5555', 'shell', 'screencap', '-p', '/data/local/tmp/ek2c_%s.png' % name], capture_output=True, timeout=12)
    print('picture on the phone:', name, p.returncode, flush=True)


def hold(inside):
    park('fairlight', inside)
    spread = '''
t = project.GetCurrentTimeline()
for n in range(1, t.GetTrackCount("audio") + 1): t.GetItemListInTrack("audio", n)[0].SetProperties({"AudioVolume": -60.0 + 4.5 * n})
result = t.GetTrackCount("audio")'''
    run(spread)
    time.sleep(1.5)
    picture('16_tracks')
    run('t = project.GetCurrentTimeline()\nwhile t.GetTrackCount("audio") > 6 and t.DeleteTrack("audio", t.GetTrackCount("audio")): pass')
    time.sleep(1.5)
    picture('6_tracks')
    sh('wincap', APP, '/tmp/ek2c_window.png')


def body():
    where = run('t = project.GetCurrentTimeline()\nresult = [(c.GetStart(), c.GetEnd()) for c in t.GetItemListInTrack("audio", 1)]')
    print('clips on track 1:', where, flush=True)
    tc = lambda f: '%02d:%02d:%02d:%02d' % (f // 90000, f // 1500 % 60, f // 25 % 60, f % 25)
    inside, late = tc(where[0][0] + 50), where[0][1]
    check('the E16 switch turns ON', switch(True))
    for _ in range(2):
        time.sleep(1.5)
        check('  the E16 itself answered', 'NOT FOUND' not in sh('macro', 'ax-tree', APP))
        check('  OFF and ON again', switch(False) and switch(True))
    time.sleep(1.5)
    check('  the E16 itself answered', 'NOT FOUND' not in sh('macro', 'ax-tree', APP))
    if fails:
        return
    one = mido.open_output('OXI E16 Test', virtual=True)
    two = mido.open_output('OXI E16 Test 2', virtual=True)
    time.sleep(1.5)
    try:
        if '--hold' in sys.argv:
            return hold(inside)
        if '--knobs' in sys.argv:
            return sixteen(one, inside)
        for secs in (3, 14):                                   # 14: longer than the router's own probe waits
            playing_on_edit(one, secs, inside, where)
        worst_stop(tc(where[-1][1] - 335))
        if '--edit' in sys.argv:
            return
        for page in ('fairlight', 'edit', 'cut', 'color'):
            a = park(page, inside)
            turns(one, 20)
            s = until(0, -18.0, 3)
            time.sleep(0.4)
            b = run(LEVELS)
            check('parked on %s: 20 turns = +2.0 dB on track 1 only' % page, changed(a, b) == {('1', 0): 2.0}, '%s after %s s' % (changed(a, b), s))
            check('  the selection is the same', a['selected'] == b['selected'], (a['selected'], b['selected']))

        a = park('fairlight', inside)
        turns(one, 10, step=-3)
        time.sleep(0.6)
        check('10 fast turns down = -3.0 dB', changed(a, run(LEVELS)) == {('1', 0): -3.0}, changed(a, run(LEVELS)))
        a = park('fairlight', inside)
        for _ in range(10):
            turns(one, 1, gap=0.004)
            turns(two, 1, gap=0.021)
        time.sleep(0.6)
        check('the same 10 turns on two sources count once', changed(a, run(LEVELS)) == {('1', 0): 1.0}, changed(a, run(LEVELS)))
        a = park('fairlight', inside)
        turns(two, 10, channel=9)
        time.sleep(0.6)
        check('the other source alone, on channel 10, works', changed(a, run(LEVELS)) == {('1', 0): 1.0}, changed(a, run(LEVELS)))
        a = park('fairlight', inside, 29.5)
        turns(one, 20)
        time.sleep(0.6)
        check('+30 dB is the end', changed(a, run(LEVELS)) == {('1', 0): 0.5}, changed(a, run(LEVELS)))

        # a gap: the second clip is taken off track 1 (all of this happens on a copy of the timeline, deleted at the end)
        run('t = project.GetCurrentTimeline()\nresult = t.DeleteClips([t.GetItemListInTrack("audio", 1)[1]], False)')
        a = park('fairlight', tc(where[1][0] + 50))
        turns(one, 20)
        time.sleep(0.6)
        b = run(LEVELS)
        check('a gap on track 1: nothing changes', len(a['1']) == len(where) - 1 and changed(a, b) == {}, changed(a, b))

        a = park('fairlight', inside)
        play()
        time.sleep(1)
        x = run(LEVELS)['tc']
        turns(one, 20)
        s = until(0, -18.0, 3)
        y = run(LEVELS)['tc']
        stop()
        b = run(LEVELS)
        check('playing on fairlight: +2.0 dB within 1 s', x != y and s is not None and s <= 1 and changed(a, b) == {('1', 0): 2.0}, '%s after %s s, %s to %s' % (changed(a, b), s, x, y))
    finally:
        one.close()
        two.close()
        check('the E16 switch turns OFF', switch(False))


def main():
    idle = int(re.search(r'"HIDIdleTime" = (\d+)', sh('ioreg', '-c', 'IOHIDSystem')).group(1)) / 1e9
    if idle < 120 and '--now' not in sys.argv:
        sys.exit('NOT STARTED: somebody used this Mac %.0f s ago, and this test switches the open project' % idle)
    lease = subprocess.run(['dispatch', 'acquire', 'davinci-resolve', '--who', ME, '--what', 'E16 knobs test', '--ttl', '600', '--wait', '30'], capture_output=True, text=True)
    if lease.returncode:
        sys.exit('FAIL  davinci-resolve is taken: ' + lease.stdout + lease.stderr)
    before, copied = None, False
    try:
        before = run('t = project.GetCurrentTimeline() if project else None\nresult = [project.GetName() if project else None, resolve.GetCurrentPage(), t and t.GetCurrentTimecode()]')
        print('open before:', before, flush=True)
        if before[0] != PROJECT and not run('result = bool(pm.LoadProject(%r))' % PROJECT, 60):
            sys.exit('FAIL  %s does not open' % PROJECT)
        assert run('result = project.GetName()') == PROJECT
        run('t = project.GetCurrentTimeline()\nfor i in range(1, project.GetTimelineCount() + 1):\n'
            '  if project.GetTimelineByIndex(i).GetName() != %r: t = project.GetTimelineByIndex(i); break\n'
            'd = t.DuplicateTimeline(%r)\nresult = project.SetCurrentTimeline(d)' % (COPY, COPY))
        assert run('result = project.GetCurrentTimeline().GetName()') == COPY
        copied = True
        body()
    finally:
        try:
            if copied:
                print('copy deleted:', run('''
d = [project.GetTimelineByIndex(i) for i in range(1, project.GetTimelineCount() + 1)]
project.SetCurrentTimeline([t for t in d if t.GetName() != %r][0])
result = project.GetMediaPool().DeleteTimelines([t for t in d if t.GetName() == %r])''' % (COPY, COPY)))
        except Exception as e:
            check('the copy of the timeline is deleted', False, e)
        try:
            if before and before[0] and before[0] != PROJECT:
                print('put back:', run('''
if project.GetName() == %r: pm.CloseProject(project)
p = pm.LoadProject(%r)
resolve.OpenPage(%r)
p.GetCurrentTimeline().SetCurrentTimecode(%r)
result = [p.GetName(), resolve.GetCurrentPage(), p.GetCurrentTimeline().GetCurrentTimecode()]''' % (PROJECT, before[0], before[1], before[2]), 60), flush=True)
        finally:
            subprocess.run(['dispatch', 'release', lease.stdout.strip().split()[-1]], capture_output=True)
    print('%d failed' % len(fails) if fails else 'ALL PASSED')
    sys.exit(1 if fails else 0)


main()
