"""e16_clip.py: the level of the audio clip under the playhead on one track, read and (with steps) changed. Run by the app
through the router (POST /run, file): args = track, dB to add, number of this call, number of a call whose end is unknown.
Nothing is selected. The new level = the level Resolve has at this moment + the dB asked for, kept inside -100 ... +30.

result = {"tl": timeline id, "clip": id or None, "name", "level", "frame", "landed": True/False/None}

Before a level is set, its call number, clip and target are written to INTENT. When Resolve did not answer (it plays on
Edit, Cut or Color) the router kills the call, and nobody knows whether that level still arrived: the next call names it as
`check` and gets the answer in "landed", so a turn is never lost and never counted twice."""
import json
import os
import re
import sys
import time
import types

INTENT = os.path.expanduser('~/.config/resolve-e16-intent.json')
# the clip list of the track lives in the router's worker between calls (reading it for each call costs more than the rest)
C = sys.modules.setdefault('_mantra_e16_cache', types.ModuleType('_mantra_e16_cache'))
if not hasattr(C, 'tracks'):
    C.tracks = {}


def frame_of(tc, rate):
    """a timecode as the frame number GetStart() counts in, drop frame too"""
    h, m, s, f = [int(x) for x in re.split('[:;.]', tc)]
    fps = int(round(rate))
    n = ((h * 60 + m) * 60 + s) * fps + f
    if ';' in tc:
        drop, minutes = fps // 15, h * 60 + m
        n -= drop * (minutes - minutes // 10)
    return n


def clips(tl, uid, track, fresh):
    c = C.tracks.get(track)
    if fresh or not c or c['tl'] != uid or time.time() - c['at'] > 1.0:
        items = [(i.GetStart(), i.GetEnd(), i) for i in (tl.GetItemListInTrack('audio', track) or [])]
        rate = re.match(r'[\d.]+', str(tl.GetSetting('timelineFrameRate')))
        c = C.tracks[track] = {'tl': uid, 'at': time.time(), 'items': items, 'rate': float(rate.group(0)) if rate else 25.0}
    return c


def under(c, frame):
    # a cross fade is an item of the track too, without a level, and lies over the clips it joins
    return next((i for a, b, i in c['items'] if a <= frame < b and level(i) is not None), None)


def level(item):
    p = item.GetProperties() or {}
    return p.get('AudioVolume')


def main(track, add, seq, check):
    tl = project.GetCurrentTimeline() if project else None      # noqa: F821  project is given by the router
    if not tl or track > tl.GetTrackCount('audio'):
        return {'tl': None, 'clip': None, 'landed': None}
    uid = tl.GetUniqueId()
    c = clips(tl, uid, track, fresh=add != 0 or check > 0)
    frame = frame_of(tl.GetCurrentTimecode(), c['rate'])
    out = {'tl': uid, 'clip': None, 'frame': frame, 'landed': None}

    if check > 0:
        out['landed'] = False
        try:
            with open(INTENT) as fh:
                was = json.load(fh)
        except (OSError, ValueError):
            was = {}
        if was.get('seq') == check:
            for _, _, i in c['items']:
                if i.GetUniqueId() == was['clip']:
                    now = level(i)
                    out['landed'] = now is not None and abs(now - was['target']) < 0.005
                    break

    item = under(c, frame)
    if item is None:
        return out
    now = level(item)
    if add:
        target = round(max(-100.0, min(30.0, now + add)), 3)
        if target != now:
            with open(INTENT + '.tmp', 'w') as fh:
                json.dump({'seq': seq, 'clip': item.GetUniqueId(), 'was': now, 'target': target}, fh)
            os.replace(INTENT + '.tmp', INTENT)
            if not item.SetProperties({'AudioVolume': target}):
                raise RuntimeError('Resolve refused the level %s' % target)
            now = target
    out.update(clip=item.GetUniqueId(), name=item.GetName(), level=now)
    return out


result = main(int(sys.argv[1]), float(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]))
