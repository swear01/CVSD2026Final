#!/usr/bin/env python3
"""power.py geometry_final.def : one VDD and one VSS ring, 2 um (P28), and at least one set of vertical VDD and VSS stripes of exactly 2 um (TA #1000978). Exit 1 if not."""
import collections, re, sys
t = open(sys.argv[1]).read(); u = int(re.search(r'UNITS DISTANCE MICRONS (\d+)', t)[1]); s = t[t.index('SPECIALNETS'):t.index('END SPECIALNETS')]; k = collections.Counter()
for b in re.split(r'\n\s*- ', s)[1:]:
    for l, w, x0, y0, x1, y1 in re.findall(r'(METAL\d+) (\d+) (?:\+ SHAPE \w+ )?\( (\d+) (\d+)[^)]*\) \( (\d+|\*) (\d+|\*)', b):
        v = x1 in ('*', x0); a, z = (y0, y1) if v else (x0, x1)
        if z != '*' and abs(int(z) - int(a)) / u > 200: k[b.split()[0], l, 'V' if v else 'H', int(w) / u] += 1
bad = []
for n in ('VDD', 'VSS'):
    if k[n, 'METAL7', 'H', 2.0] != 2 or k[n, 'METAL8', 'V', 2.0] != 2: bad.append(f'{n} ring is not one 2 um ring')
    if not k[n, 'METAL6', 'V', 2.0]: bad.append(f'no vertical {n} stripe of exactly 2 um')
print('power:', ', '.join(f'{a} {b} {c} {d}: {n}' for (a, b, c, d), n in sorted(k.items())), '->', '; '.join(bad) or 'ok'); sys.exit(bool(bad))
