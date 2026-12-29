#!/usr/bin/env python3
"""last.json -> every place that shows or says a number of the last version.

  python3 last.py [placement.png]      then: say.py (new speech), make in ../slides, build.js
name; cycles PAT2 + PAT5; ns: outside clock; area: die in mm^2.
It writes LAST in data.js, the numbers in narration.txt, ../slides/last.tex and, with a picture, the layout `last` in layouts.js (needs Pillow)."""
import base64, io, json, os, re, sys
os.chdir(os.path.dirname(os.path.abspath(__file__)))
L = json.load(open('last.json')); V16, V6, OLD = 3.11156, 3.85667, (3.4881, 80.117)      # OLD: area and time of v28.7
us = L['cycles'] * L['ns'] / 1000; L['score'] = round(us * L['area'] / 100, 4); score = f"{L['score']:.2f}"
WORD = 'zero one two three four five six seven eight nine ten eleven twelve'.split()
more, less = round((L['area'] / OLD[0] - 1) * 100), round((1 - us / OLD[1]) * 100); assert more >= 1 and less >= 1, 'the sentence about area and time does not fit'

def put(path, *subs):
    s = open(path).read()
    for pat, new, n in subs:
        s, k = re.subn(pat, lambda m: new, s); assert k == n, (path, pat, k)
    open(path, 'w').write(s)

put('data.js', (r'window\.LAST = \{.*\};', 'window.LAST = ' + json.dumps(L) + ';', 1))
put('narration.txt', (r'down to \d\.\d\d\.', f'down to {score}.', 2), (r'\w+ percent more area, \w+ percent less time\.', f'{WORD[more].capitalize()} percent more area, {WORD[less]} percent less time.', 1))
if L['ns'] != 1.04: print('ATTENTION: the clock is not 1.04 ns. Change the text of the scene after (1.04 / 1.56 ns) in narration.txt and look at its pictures.')
io_ = 22016 * L['ns'] / 1000
with open('../slides/last.tex', 'w') as f:
    f.write('% made by ../talk/last.py from last.json\n')
    for k, v in dict(Ns=f"{L['ns']:.2f}", Core=f"{L['ns'] * 1.5:.2f}", Cycles=f"{L['cycles']:,}", Time=f'{us:.1f}', Area=f"{L['area']:.3f}", Score=score, Io=f'{io_:.1f}', Rest=f'{us - io_:.1f}', More=WORD[more].capitalize(), Less=WORD[less],
                     VsHanded=round((1 - L['score'] / V16) * 100), VsSix=round((1 - L['score'] / V6) * 100)).items(): f.write(f'\\newcommand{{\\last{k}}}{{{v}}}\n')
if len(sys.argv) > 1:
    from PIL import Image
    im = Image.open(sys.argv[1]).convert('RGB'); im.thumbnail((640, 640), Image.LANCZOS); b = io.BytesIO(); im.point(lambda x: min(255, int(x * 1.6))).save(b, 'webp', quality=80, method=6)
    put('layouts.js', (r'"(v28\.8|last)": "data:[^"]*"', '"last": "data:image/webp;base64,' + base64.b64encode(b.getvalue()).decode() + '"', 1))
print(L['name'], 'score', L['score'], f"against v16 {L['score'] / V16 - 1:+.1%}, against v6 {L['score'] / V6 - 1:+.1%}, area +{more} %, time -{less} %, compute {us - io_:.1f} us")
