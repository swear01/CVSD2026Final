"""craft2.py DIR : 84 images with one flat strip in noise (all seams go through a few slabs, so slabs shrink to the minimum width 6, windows touch one zone, replays repeat). Fixed seeds."""
import os, random, sys
D = sys.argv[1]; os.makedirs(D, exist_ok=True); r = random.Random(3)
for s in range(8):
    for v in range(3):
        a = 24*s; b = min(a+24, 188)
        if v == 1: a += 1; b -= 1
        if v == 2: b = min(a+23, 188)
        d = bytearray()
        for y in range(128):
            for x in range(188): d.append((40 if v != 2 else 40+(x & 1)) if a <= x < b else r.choice([0, 255]) if (x*7+y) % 3 else r.randrange(256))
        open(f'{D}/s{s}_{v}.raw', 'wb').write(d)
r = random.Random(5)
for n in range(60):
    w = r.randrange(20, 34); a = r.randrange(0, 189-w); b = a+w; d = bytearray(); k = r.randrange(4)
    for y in range(128):
        for x in range(188): d.append((40 if k < 2 else 40+(x & 1)*(k-1) if k == 2 else 40+((x*x) % 3)) if a <= x < b else r.randrange(256))
    open(f'{D}/r{n}_{a}_{w}_{k}.raw', 'wb').write(d)
