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
    def __init__(self, items, tc, rate='25'):
        self.items, self.tc, self.rate = items, tc, rate
    GetTrackCount = lambda s, k: 1
    GetUniqueId = lambda s: str(id(s))
    GetItemListInTrack = lambda s, k, n: s.items
    GetSetting = lambda s, k: s.rate
    GetCurrentTimecode = lambda s: s.tc
    GetCurrentTimeline = lambda s: s                            # its own project too


home = tempfile.mkdtemp()
os.makedirs(home + '/.config')
os.environ['HOME'] = home


def call(tl, add=0, seq=1, check=0):
    sys.argv = ['x', '1', str(add), str(seq), str(check)]
    g = {'project': tl}
    exec(compile(SRC, 'e16_clip.py', 'exec'), g)
    return g['result']


# a fade of 20 frames over the cut at 100, listed between the two clips as Resolve does
one, fade, two = Item(0, 100, 'one', -5.0), Item(90, 110, 'fade'), Item(100, 200, 'two', -8.0)
t = Timeline([one, fade, two], '00:00:04:05')                   # frame 105: under the fade, in clip two
r = call(t, 0.3)
assert (r['clip'], r['level']) == ('two', -7.7), r
t.tc = '00:00:03:20'                                            # frame 95: under the fade, in clip one
assert call(t)['clip'] == 'one'
t.tc = '00:00:08:00'
assert call(t, 1)['clip'] is None and two.p['AudioVolume'] == -7.7

# drop frame: 00:01:00;02 is frame 1800, 00:10:00;00 is frame 17982
for tc, f in (('00:01:00;02', 1800), ('00:10:00;00', 17982)):
    assert call(Timeline([], tc, '29.97 DF'))['frame'] == f

# the call whose end is unknown: it landed / it did not
t.tc = '00:00:01:00'
call(t, 2, seq=7)
assert one.p['AudioVolume'] == -3.0 and call(t, check=7)['landed'] is True
one.p['AudioVolume'] = -5.0
assert call(t, check=7)['landed'] is False and call(t, check=99)['landed'] is False
print('ALL PASSED')
