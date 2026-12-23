#!/usr/bin/env python3
"""Edit versions in Resolve: EDIT V1, EDIT V2 ... (Marko, 22.12.2026: "We create edit version one, edit version two ... so there is no confusion").

  edit_versions.py snapshot OUT.json "<timeline>"     every item of one timeline to a file (read only)
  edit_versions.py check VERSIONS.md [--bin "2 TIMELINES"] [--same "EDIT V1=SNAPSHOT.json"] [--graphics "NAME BAR,SOURCE LINE"]

check is GREEN when: the bin holds only timelines named EDIT V<n>, numbered 1..n without a hole; none has a disabled item or
track; above V1 no two pictures lie over each other (copies; --graphics: tracks with these names are
graphics, they may); --same: that timeline equals the snapshot item by item;
VERSIONS.md has one line "EDIT V<n>" for each, and no more. Read only: it never opens or changes a timeline.
"""
import json, re, sys
sys.path.append("/Library/Application Support/Blackmagic Design/DaVinci Resolve/Developer/Scripting/Modules")

def project():
    import DaVinciResolveScript as d
    r = d.scriptapp("Resolve")
    if not r: sys.exit("RED: Resolve does not answer")
    return r.GetProjectManager().GetCurrentProject()

def timelines(p):
    return {t.GetName(): t for t in (p.GetTimelineByIndex(i) for i in range(1, p.GetTimelineCount() + 1))}

def describe(t):
    tracks = []
    for kind in ("video", "audio", "subtitle"):
        for n in range(1, t.GetTrackCount(kind) + 1):
            items = [[i.GetName(), i.GetStart(), i.GetEnd(), i.GetLeftOffset(), bool(i.GetClipEnabled())]
                     for i in (t.GetItemListInTrack(kind, n) or [])]
            tracks.append({"kind": kind, "n": n, "on": bool(t.GetIsTrackEnabled(kind, n)), "items": items})
    return {"start": t.GetStartFrame(), "end": t.GetEndFrame(), "tracks": tracks}

def folder(f, name):
    if f.GetName() == name: return f
    for s in f.GetSubFolderList() or []:
        hit = folder(s, name)
        if hit: return hit

def faults(d, graphics=()):      # graphics: numbers of the video tracks that may lie over others
    out = []
    for t in d["tracks"]:
        w = f"{t['kind']} {t['n']}"
        if not t["on"]: out.append(f"track {w} is off")
        out += [f"disabled on {w}: {i[0]}" for i in t["items"] if not i[4]]
    up = [(i, t["n"]) for t in d["tracks"] if t["kind"] == "video" and t["n"] > 1 and t["n"] not in graphics for i in t["items"] if i[4]]
    for a in range(len(up)):
        for b in range(a + 1, len(up)):
            (x, m), (y, n) = up[a], up[b]
            if x[1] < y[2] and y[1] < x[2]: out.append(f"overlap: {x[0]} (V{m}) and {y[0]} (V{n}) from {max(x[1], y[1])}")
    return out

def main(a):
    if a[:1] == ["snapshot"] and len(a) == 3:
        d = describe(timelines(project())[a[2]])
        json.dump(d, open(a[1], "w", encoding="utf-8"), ensure_ascii=False, indent=1)
        return print("saved", sum(len(t["items"]) for t in d["tracks"]), "items, end", d["end"])
    if a[:1] != ["check"] or len(a) < 2: sys.exit(__doc__)
    opt = lambda k, v=None: a[a.index(k) + 1] if k in a else v
    p, bad = project(), []
    ts = timelines(p)
    b = folder(p.GetMediaPool().GetRootFolder(), opt("--bin", "2 TIMELINES"))
    seen = sorted(c.GetName() for c in b.GetClipList() if c.GetClipProperty("Type") == "Timeline") if b else []
    bad += [f"in the edits bin but not a version: {n}" for n in seen if not re.fullmatch(r"EDIT V\d+", n)]
    nums = sorted(int(n[6:]) for n in seen if re.fullmatch(r"EDIT V\d+", n))
    if not nums or nums != list(range(1, len(nums) + 1)): bad.append(f"version numbers {nums}")
    for n in nums:
        t = ts[f"EDIT V{n}"]; d = describe(t); names = opt("--graphics", "").split(",")
        g = [k for k in range(2, t.GetTrackCount("video") + 1) if t.GetTrackName("video", k) in names]
        bad += [f"EDIT V{n}: {x}" for x in faults(d, g)]
        print(f"EDIT V{n}: end {d['end']}, items " + ", ".join(f"{t['kind'][0].upper()}{t['n']}={len(t['items'])}" for t in d["tracks"]))
    if opt("--same"):
        name, f = opt("--same").split("=", 1)
        if name not in ts: bad.append(f"{name} is not there")
        elif describe(ts[name]) != json.load(open(f, encoding="utf-8")): bad.append(f"{name} differs from {f}")
        else: print(name, "equals the snapshot")
    try: text = open(a[1], encoding="utf-8").read()
    except OSError: text = ""; bad.append("no VERSIONS.md")
    listed = [int(x) for x in re.findall(r"(?m)^\W*EDIT V(\d+)\b", text)]
    if sorted(listed) != nums: bad.append(f"VERSIONS.md lists {listed}, Resolve has {nums}")
    print("GREEN" if not bad else "RED\n  " + "\n  ".join(bad))
    return 1 if bad else 0

if __name__ == "__main__": sys.exit(main(sys.argv[1:]))
