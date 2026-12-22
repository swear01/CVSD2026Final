#!/usr/bin/env python3
"""trace_cmp.py REF OTHER [--strict]   compare two SEAM trace files (or sim logs containing SEAM lines); show the first difference.
Line: SEAM n t zf zg so : d0..d127 (decimal; 0x.. accepted). On seam 1 (cold pass, no shrink) t/zf/zg/so are ignored unless --strict.
Exit 0 identical, 1 different."""
import re, sys
def load(p):
    r = {}
    for ln in open(p, errors='replace'):
        m = re.search(r'\bSEAM\s+(.*?)\s*:\s*(.*)$', ln)
        if not m: continue
        h = [int(x, 0) for x in m.group(1).split()]; d = [int(x, 0) for x in m.group(2).split()]
        if len(h) == 5: r.setdefault(h[0], (h[1:], d))
    return r
a = [x for x in sys.argv[1:] if not x.startswith('--')]; strict = '--strict' in sys.argv
if len(a) != 2: sys.exit(__doc__)
R, O = load(a[0]), load(a[1]); names = ['t', 'zf', 'zg', 'so']
print(f'{a[0]}: {len(R)} seams   {a[1]}: {len(O)} seams')
for n in sorted(R):
    if n not in O:
        print(f'FIRST DIFF: seam {n} missing in {a[1]} (last seam present: {max(O) if O else 0})'); sys.exit(1)
    (rh, rd), (oh, od) = R[n], O[n]
    hd = [(names[i], rh[i], oh[i]) for i in range(4) if rh[i] != oh[i] and (strict or n > 1)]
    bad = [i for i in range(min(len(rd), len(od))) if rd[i] != od[i]] + ([-1] if len(rd) != len(od) else [])
    if hd or bad:
        print(f'FIRST DIFF: seam {n}')
        for k, x, y in hd: print(f'  header {k}: ref {x}  got {y}')
        if bad:
            print(f'  {len(bad)} rows differ; first rows (row: ref got, as slab.lane):')
            for i in bad[:8]:
                if i >= 0: print(f'   row {i:3d}: ref {rd[i]} ({rd[i]>>5}.{rd[i]&31})  got {od[i]} ({od[i]>>5}.{od[i]&31})')
            print(f'  ref d[max(0,r-3)..r+3] around first bad row r={bad[0]}:')
            r = max(bad[0], 0); lo = max(0, r - 3)
            print('   ref', rd[lo:r + 4]); print('   got', od[lo:r + 4])
        sys.exit(1)
extra = sorted(set(O) - set(R))
print(f'IDENTICAL over {len(R)} seams' + (f' (note: {len(extra)} extra seams in {a[1]})' if extra else '')); sys.exit(0)
