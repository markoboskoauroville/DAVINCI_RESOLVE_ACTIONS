"""scripts/e16_clip.py against a made-up timeline, no Resolve: cross fades, drop frame, the call whose end is unknown."""
import os
import sys
import tempfile

SRC = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'scripts', 'e16_clip.py')).read()


class Item:
    def __init__(self, a, b, name, level=None):
        self.a, self.b, self.name, self.p = a, b, name, {'TransitionType': 'Cross Fade 0 dB'} if level is None else {'AudioVolume': level}
    GetStart = lambda s: s.a
    GetEnd = lambda s: s.b
    GetName = GetUniqueId = lambda s: s.name
    GetProperties = lambda s: dict(s.p)
    def SetProperties(self, p):
        self.p.update(p)
        return True


class Timeline:
    """tracks: the items of audio track 1, 2, ..."""
    def __init__(self, tracks, tc, rate='25'):
        self.tracks, self.tc, self.rate = tracks, tc, rate
    GetTrackCount = lambda s, k: len(s.tracks)
    GetUniqueId = lambda s: str(id(s))
    GetItemListInTrack = lambda s, k, n: s.tracks[n - 1]
    GetSetting = lambda s, k: s.rate
    GetCurrentTimecode = lambda s: s.tc
    GetStartFrame = lambda s: 0
    GetEndFrame = lambda s: 200
    def SetCurrentTimecode(self, tc):
        self.tc = tc
        self.sets = getattr(self, 'sets', 0) + 1
        return True
    GetCurrentTimeline = lambda s: s                            # its own project too


home = tempfile.mkdtemp()
os.makedirs(home + '/.config')
os.environ['HOME'] = home


def call(tl, steps='', seq=1, check=0, scroll=0):
    sys.argv = ['x', steps, str(seq), str(check), str(scroll)]
    g = {'project': tl}
    exec(compile(SRC, 'e16_clip.py', 'exec'), g)
    return g['result']


# a fade of 20 frames over the cut at 100, listed between the two clips as Resolve does
one, fade, two = Item(0, 100, 'one', -5.0), Item(90, 110, 'fade'), Item(100, 200, 'two', -8.0)
t = Timeline([[one, fade, two]], '00:00:04:05')                 # frame 105: under the fade, in clip two
assert call(t, '1:0.3')['levels'] == [-7.7]
t.tc = '00:00:03:20'                                            # frame 95: under the fade, in clip one
assert call(t)['levels'] == [-5.0]
t.tc = '00:00:08:00'
assert call(t, '1:1')['levels'] == [None] and two.p['AudioVolume'] == -7.7

# drop frame: 00:01:00;02 is frame 1800, 00:10:00;00 is frame 17982
for tc, f in (('00:01:00;02', 1800), ('00:10:00;00', 17982)):
    assert call(Timeline([[]], tc, '29.97 DF'))['frame'] == f

# six tracks, a gap on track 3: every track alone, two at once, tracks that are not there
six = [Item(0, 100, 'c%d' % n, -20.0) for n in range(1, 7)]
t = Timeline([[c] if n != 2 else [] for n, c in enumerate(six)], '00:00:01:00')
now = lambda: [c.p['AudioVolume'] for c in six]
assert call(t)['levels'] == [-20.0, -20.0, None, -20.0, -20.0, -20.0]
for n in range(1, 17):
    was = now()
    r = call(t, '%d:0.5' % n)
    assert [i + 1 for i, (a, b) in enumerate(zip(was, now())) if a != b] == ([n] if n in (1, 2, 4, 5, 6) else []), n
    assert len(r['levels']) == 6 and r['levels'] == [v if i != 2 else None for i, v in enumerate(now())]
assert call(t, '2:-1.5,6:2')['levels'] == [-19.5, -21.0, None, -19.5, -19.5, -17.5]
assert call(t, '1:99,2:-99')['levels'][:2] == [30.0, -100.0]

# a press of a knob: "=0.0" sets the level itself; no clip (3) and no track (9) = nothing
six[0].p['AudioVolume'] = -33.3
assert call(t, '1:=0.0,2:0.5,3:=0.0,9:=0.0', seq=5)['levels'] == [0.0, -99.5, None, -19.5, -19.5, -17.5]
assert sorted(call(t, check=5)['landed']) == [1, 2]
assert call(t, '1:=0.0', seq=6)['levels'][0] == 0.0 and call(t, check=6)['landed'] == [1]
assert call(t, '1:=-0.3')['levels'][0] == -0.3

# more than 16 tracks: the E16 has 16 knobs
assert len(call(Timeline([[Item(0, 100, 'x', 0.0)]] * 20, '00:00:01:00'))['levels']) == 16

# the call whose end is unknown: each track by itself landed or not
for c in six:
    c.p['AudioVolume'] = -10.0
call(t, '1:2,4:3,6:-1', seq=7)
six[3].p['AudioVolume'] = -10.0                                 # as if the call was killed between two sets
assert sorted(call(t, check=7)['landed']) == [1, 6]
assert call(t, check=99)['landed'] == [] and call(t)['landed'] is None
# at the end of the range nothing is set, and that counts as landed: the turn is not kept for ever
six[0].p['AudioVolume'] = 30.0
call(t, '1:1', seq=8)
assert call(t, check=8)['landed'] == [1]

# one track refuses: the others still get theirs
six[0].p['AudioVolume'] = -10.0
six[0].SetProperties = lambda p: False
r = call(t, '1:1,2:1')
assert (r['levels'][0], r['levels'][1], r['refused']) == (-10.0, -9.0, [1]), r
assert call(None)['levels'] == []

# knob 16: the playhead moves by frames, inside the timeline; no level is touched, the levels are those of the new place
a, b = Item(0, 100, 'a', -3.0), Item(100, 200, 'b', -9.0)
t = Timeline([[a, b]], '00:00:03:24')                           # frame 99, the last of a
r = call(t, scroll=1)
assert (r['frame'], t.tc, r['levels']) == (100, '00:00:04:00', [-9.0]), (r, t.tc)
assert (call(t, scroll=-26)['frame'], t.tc) == (74, '00:00:02:24')
assert (a.p['AudioVolume'], b.p['AudioVolume']) == (-3.0, -9.0)
assert call(t, scroll=-5000)['frame'] == 0 and call(t, scroll=5000)['frame'] == 199
n = t.sets
assert call(t, scroll=3)['frame'] == 199 and call(t)['frame'] == 199 and t.sets == n      # at the end, or no turn: nothing set
t.tc = '00:00:10:00'                                            # parked behind the end: a turn right never jumps back
assert call(t, scroll=1)['frame'] == 250 and call(t, scroll=-1)['frame'] == 199
t.tc = '00:00:03:24'                                            # a level and a scroll in one call: the level is of the old place
assert call(t, '1:1', scroll=1)['levels'] == [-9.0] and a.p['AudioVolume'] == -2.0

# what the timecode on the E16's screen counts with; a timeline without audio has its own rate too
r = call(Timeline([[]], '00:01:00;02', '29.97 DF'))
assert (r['frame'], r['rate'], r['drop'], r['end']) == (1800, 29.97, True, 200), r
r = call(Timeline([], '00:00:01:00', '24'))
assert (r['frame'], r['rate'], r['drop']) == (24, 24.0, False), r

# frame -> timecode and back, drop frame too, over every minute rule
g = {'project': None}
sys.argv = ['x', '', '1', '0', '0']
exec(compile(SRC, 'e16_clip.py', 'exec'), g)
for rate, sep in ((25.0, ':'), (23.976, ':'), (29.97, ';'), (59.94, ';'), (30.0, ':')):
    for f in list(range(0, 40000, 7)) + [1799, 1800, 1801, 3599, 3600, 17981, 17982, 17983, 107892]:
        assert g['frame_of'](g['tc_of'](f, rate, sep), rate) == f, (rate, f)
assert g['tc_of'](1800, 29.97, ';') == '00:01:00;02' and g['tc_of'](90000, 25.0, ':') == '01:00:00:00'
print('script: ALL PASSED')
