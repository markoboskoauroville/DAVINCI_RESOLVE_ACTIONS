#!/usr/bin/env python3
"""The multicam keys (Marko, 23.12.2026): G1 / G2 cut to angle 1 / 2, G3 multicam mode, G4 / G5 switch to angle 1 / 2 without
a cut. Reads the table in app/MultiCam.swift and the shortcuts scripts/resolve_keys_add.py writes: both must say the same.
    python3 tests/test_multicam_keys.py"""
import os, re, sys
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "scripts"))
import resolve_keys_add as rk

WANTED = {1: "editMulticamCutToAngle1", 2: "editMulticamCutToAngle2", 3: "timelineMulticamEditing",
          4: "editMulticamSwitchToAngle1", 5: "editMulticamSwitchToAngle2"}
KEY = {(20, "HYPER"): rk.HYPER | 0x33, (83, "CUT"): 0x3C000031, (84, "CUT"): 0x3C000032,          # Mac key code, modifiers
       (83, "PAD"): 0x20000031, (84, "PAD"): 0x20000032}                                       # -> code in the preset

src = open(os.path.join(ROOT, "app", "MultiCam.swift"), encoding="utf-8").read()
rows = re.findall(r'MultiCamKey\(key: (\d), action: "(\w+)", code: (\d+), mods: (\w+),', src)
table = {int(k): (a, (int(c), m)) for k, a, c, m in rows}
bad = 0
def check(ok, what):
    global bad
    print(("ok    " if ok else "FAIL  ") + what); bad += not ok

check(len(rows) == 5, "five rows in the table")
for k, a in WANTED.items():
    got = table.get(k, (None, None))
    check(got[0] == a, "G%d is %s (is %s)" % (k, a, got[0]))
    check(got[1] in KEY and rk.WANT.get(a) == KEY[got[1]], "G%d sends the shortcut of the preset" % k)
check(len(set(rk.WANT.values())) == len(rk.WANT), "no shortcut is written twice")
print("all passed" if not bad else "%d failed" % bad)
sys.exit(1 if bad else 0)
