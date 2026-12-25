"""e16_clip.py: the levels of the audio clips under the playhead on tracks 1 to 16, read and (with steps) changed, in one call.
Run by the app through the router (POST /run, file): args = steps as "track:dB,track:=dB" (or empty), number of this call, number
of a call whose end is unknown (0 = none). Nothing is selected, the playhead is never moved. The new level = the level Resolve has at this moment + the dB
asked for ("=dB": that level itself, a press of the knob), kept inside -100 ... +30.

result = {"tl": timeline id, "frame", "rate", "drop": drop frame, "end": the frame after the last, "levels": one for each track there is (None = no clip), "landed": tracks or None,
"refused": tracks}

Before levels are set, the call's number and each track's clip and target are written to INTENT. When Resolve did not answer (it
plays on Edit, Cut or Color) the router kills the call, and nobody knows which levels still arrived: the next call names it as
`check` and gets the tracks that did in "landed", so a turn is never lost and never counted twice."""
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


def rate_of(tl):
    r = re.match(r'[\d.]+', str(tl.GetSetting('timelineFrameRate')))
    return float(r.group(0)) if r else 25.0


def clips(tl, uid, track, fresh):
    c = C.tracks.get(track)
    if fresh or not c or c['tl'] != uid or time.time() - c['at'] > 1.0:
        items = [(i.GetStart(), i.GetEnd(), i) for i in (tl.GetItemListInTrack('audio', track) or [])]
        c = C.tracks[track] = {'tl': uid, 'at': time.time(), 'items': items, 'rate': rate_of(tl)}
    return c


def level(item):
    p = item.GetProperties() or {}
    return p.get('AudioVolume')


def under(c, frame):
    """the clip under the playhead and its level"""
    for a, b, i in c['items']:
        if a <= frame < b:
            v = level(i)
            if v is not None:       # a cross fade is an item of the track too, without a level, and lies over the clips it joins
                return i, v
    return None, None


def landed(tl, uid, check):
    """the tracks of call `check` whose clip has the level that was asked for"""
    try:
        with open(INTENT) as fh:
            was = json.load(fh)
    except (OSError, ValueError):
        return []
    if was.get('seq') != check:
        return []
    out = []
    for n, (clip, target) in ((int(n), v) for n, v in was['tracks'].items()):
        if n > tl.GetTrackCount('audio'):
            continue
        item = next((i for _, _, i in clips(tl, uid, n, fresh=True)['items'] if i.GetUniqueId() == clip), None)
        now = level(item) if item else None
        if now is not None and abs(now - target) < 0.005:
            out.append(n)
    return out


def main(steps, seq, check):
    tl = project.GetCurrentTimeline() if project else None      # noqa: F821  project is given by the router
    if not tl:
        return {'tl': None, 'frame': None, 'levels': [], 'landed': None, 'refused': []}
    uid = tl.GetUniqueId()
    count = min(16, tl.GetTrackCount('audio'))
    add = {int(n): dB for n, dB in (s.split(':') for s in steps.split(',') if s)}
    out = {'tl': uid, 'frame': None, 'landed': landed(tl, uid, check) if check > 0 else None, 'refused': []}
    lists = {n: clips(tl, uid, n, fresh=n in add) for n in range(1, count + 1)}
    rate = lists[1]['rate'] if lists else rate_of(tl)
    tc = tl.GetCurrentTimecode()
    frame = out['frame'] = frame_of(tc, rate)
    out.update(rate=rate, drop=';' in tc, end=tl.GetEndFrame())
    found = {n: under(c, frame) for n, c in lists.items()}

    todo = {n: (found[n][0], round(max(-100.0, min(30.0, float(dB[1:]) if dB[0] == '=' else found[n][1] + float(dB))), 3))
            for n, dB in add.items() if n in found and found[n][0] is not None}
    if todo:
        with open(INTENT + '.tmp', 'w') as fh:
            json.dump({'seq': seq, 'tracks': {n: (i.GetUniqueId(), target) for n, (i, target) in todo.items()}}, fh)
        os.replace(INTENT + '.tmp', INTENT)
    for n, (item, target) in todo.items():
        if target == found[n][1]:
            continue
        if item.SetProperties({'AudioVolume': target}):
            found[n] = (item, target)
        else:
            out['refused'].append(n)
    out['levels'] = [found[n][1] for n in range(1, count + 1)]
    return out


result = main(sys.argv[1], int(sys.argv[2]), int(sys.argv[3]))
