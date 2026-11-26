"""Import one media file and set its Resolve source Start TC.

Run only through resolve-run:
    resolve-run --who copilot-ltc -- "Import LTC Timecode.py" /path/file.mov 04:11:50:20
"""
import os
import sys


def fail(message):
    raise RuntimeError(message)


if len(sys.argv) != 3:
    fail("usage: Import LTC Timecode.py <absolute-media-path> <HH:MM:SS:FF>")

path = os.path.abspath(os.path.expanduser(sys.argv[1]))
timecode = sys.argv[2].strip()
if not os.path.isfile(path):
    fail("media file does not exist: " + path)

parts = timecode.split(":")
if len(parts) != 4 or not all(p.isdigit() for p in parts):
    fail("timecode must be HH:MM:SS:FF")

pool = project.GetMediaPool() if project else None
if pool is None:
    fail("open a Resolve project before importing")

def folders(folder):
    yield folder
    for child in folder.GetSubFolderList():
        yield from folders(child)


item = None
for folder in folders(pool.GetRootFolder()):
    for candidate in folder.GetClipList():
        props = candidate.GetClipProperty()
        if isinstance(props, dict) and props.get("File Path") == path:
            item = candidate
            break
    if item is not None:
        break

imported_now = False
if item is None:
    imported = pool.ImportMedia([path]) or []
    for candidate in imported:
        props = candidate.GetClipProperty()
        if isinstance(props, dict) and props.get("File Path") == path:
            item = candidate
            imported_now = True
            break
    if item is None and imported:
        item = imported[0]
        imported_now = True

if item is None:
    fail("Resolve did not import the media file")

before = item.GetClipProperty("Start TC")
if not item.SetClipProperty("Start TC", timecode):
    fail("Resolve refused Start TC " + timecode)

after = item.GetClipProperty("Start TC")
if str(after) != timecode:
    fail("Resolve did not retain Start TC; requested %s, read %s" % (timecode, after))

pool.SetSelectedClip(item)
resolve.OpenPage("media")

result = {
    "path": path,
    "name": item.GetName(),
    "importedNow": imported_now,
    "startTCBefore": before,
    "startTCAfter": after,
    "project": project.GetName(),
    "selected": True,
}
