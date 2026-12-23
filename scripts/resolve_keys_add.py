#!/usr/bin/env python3
"""resolve_keys_add.py: adds shortcuts to Marko's Resolve keyboard preset (the first one, the one in use), keeping the ones
there. Marko, 21.12.2026: "Please create a shortcut for switching angle and map it to these buttons. The shortcut ... with
the modifier key Command Option Control Shift." Resolve reads the file at start and writes it when it quits: run it only
while Resolve is closed. A copy of the file is kept beside it (.bak-<time>) first.

    python3 resolve_keys_add.py            the MULTICAM shortcuts (⌘⌥⌃⇧ 3 Multicam Editing, ⌃⌥⌘ Num 1 / 2 Cut to, Num 1 / 2 Switch to Angle 1 / 2)
    python3 resolve_keys_add.py --check    only says what is missing

Format (OXI_CONTROLLER tools/resolve_keys.py): <PresetListBA> hex of a Qt stream: uint32 presets, uint32 1, QString name,
uint32 blob length (everything after it), uint32 1, uint32 actions, per action QString id, uint32 shortcuts, per shortcut
uint32 keys + key codes (key | 0x02000000 ⇧, 0x04000000 ⌘, 0x08000000 ⌥, 0x10000000 ⌃, 0x20000000 keypad).
"""
import os, re, shutil, struct, subprocess, sys, time

PRESET = os.path.expanduser("~/Library/Preferences/Blackmagic Design/DaVinci Resolve/keyboard.preset.xml")
HYPER = 0x1E000000
PAD, CUT = 0x20000000, 0x3C000000        # keypad; keypad + ⌃⌥⌘
WANT = {"timelineMulticamEditing": HYPER | 0x33,                                                  # G3
        "editMulticamCutToAngle1": CUT | 0x31, "editMulticamCutToAngle2": CUT | 0x32,              # G1, G2 (v30)
        "editMulticamSwitchToAngle1": PAD | 0x31, "editMulticamSwitchToAngle2": PAD | 0x32}        # G4, G5 (v30)          # G4, G5 (v30)


def parse(b):
    p = 0
    def u32():
        nonlocal p; v = struct.unpack(">I", b[p:p + 4])[0]; p += 4; return v
    def qstr():
        nonlocal p; n = u32(); s = b[p:p + n].decode("utf-16-be"); p += n; return s
    head = b[:8]; p = 8; name = qstr(); size_at = p; u32(); one = u32(); count = u32()
    acts = []
    for _ in range(count):
        aid = qstr(); keys = []
        for _ in range(u32()): keys.append([u32() for _ in range(u32())])
        acts.append([aid, keys])
    return head, name, one, acts, b[p:]


def build(head, name, one, acts, tail):
    q = lambda s: struct.pack(">I", len(s.encode("utf-16-be"))) + s.encode("utf-16-be")
    body = struct.pack(">II", one, len(acts))
    for aid, keys in acts:
        body += q(aid) + struct.pack(">I", len(keys))
        for seq in keys: body += struct.pack(">I", len(seq)) + b"".join(struct.pack(">I", k) for k in seq)
    body += tail
    return head + q(name) + struct.pack(">I", len(body)) + body


def main():
    x = open(PRESET, encoding="utf-8").read()
    m = re.search(r"<PresetListBA>([0-9a-f]+)</PresetListBA>", x)
    b = bytes.fromhex(m.group(1))
    head, name, one, acts, tail = parse(b)
    assert build(head, name, one, acts, tail) == b, "the preset does not read back the same: not touched"
    taken = {seq[0]: aid for aid, keys in acts for seq in keys if len(seq) == 1}
    byid = {aid: keys for aid, keys in acts}
    todo = []
    for aid, code in WANT.items():
        if aid not in byid: print("no action", aid, "in the preset"); return 1
        if [code] in byid[aid]: print("already:", aid); continue
        if code in taken: print("taken: %s has the key %X" % (taken[code], code)); return 1
        todo.append((aid, code))
    if not todo or "--check" in sys.argv:
        print("to add:", todo or "nothing"); return 0
    if subprocess.run(["pgrep", "-x", "Resolve"], capture_output=True).returncode == 0:
        print("DaVinci Resolve is running: quit it first (it writes this file when it quits)"); return 1
    for aid, code in todo: byid[aid].append([code]); print("added:", aid)
    nb = build(head, name, one, acts, tail)
    assert parse(nb)[3] == acts
    shutil.copy(PRESET, PRESET + ".bak-" + time.strftime("%Y%m%d-%H%M%S"))
    open(PRESET, "w", encoding="utf-8").write(x[:m.start(1)] + nb.hex() + x[m.end(1):])
    print("written:", PRESET); return 0


if __name__ == "__main__":
    sys.exit(main())
