"""The strip reader of resolve-shotmatch on saved Color page captures (no Resolve needed). usage: test CAPTURE.png graded selected ..."""
import importlib.machinery, importlib.util, os, sys
from PIL import Image
P = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'scripts', 'resolve-shotmatch')
sp = importlib.util.spec_from_loader('sm', importlib.machinery.SourceFileLoader('sm', P)); sm = importlib.util.module_from_spec(sp); sp.loader.exec_module(sm)
def read(f):
    im = Image.open(f).convert('RGB')
    sm.nodes = lambda depth=4: []; sm.strip_frame = lambda ns: {'x': 0, 'y': 721, 'w': 2560, 'h': 152}
    sm.window = lambda: {'x': 0, 'y': 25, 'w': im.width, 'h': im.height}; sm.shot = lambda: im
    c = sm.Strip('t').clips
    return len(c), [x['n'] for x in c if x['graded']], [x['n'] for x in c if x['selected']]
bad = 0
for i in range(1, len(sys.argv), 4):
    f, n, g, s = sys.argv[i:i + 4]; got = read(f); L = lambda t: [int(x) for x in t.split(',') if x]
    ok = got == (int(n), L(g), L(s)); bad += not ok; print('ok ' if ok else 'BAD', os.path.basename(f), got)
sys.exit(bool(bad))
