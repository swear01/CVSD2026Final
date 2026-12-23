#!/usr/bin/env python3
"""area.py DC_netlist.v stage.v[.gz] ... : std-cell area by origin at each APR stage, from netlists and the cell LEF.
kept/up/down = instances of the DC netlist by drive change; new cells by Innovus name prefix."""
import re, sys, gzip, glob
from collections import defaultdict
LEF = '/var/tmp/v7/library/lef/tsmc13fsg_8lm_cic.lef'
A = {}; m = None
for l in open(LEF, errors='replace'):
    w = l.split()
    if len(w) == 2 and w[0] == 'MACRO': m = w[1]
    elif m and w[:1] == ['SIZE']: A[m] = float(w[1]) * float(w[3])
def net(p):
    t = (gzip.open(p, 'rt') if p.endswith('.gz') else open(p)).read(); r = {}; mod = ''
    for x in re.finditer(r'^\s*(\w+)\s+(\\\S+ |\w+)\s*\(', t, re.M):
        a, b = x[1], x[2].strip()
        if a == 'module': mod = b
        elif a in A: r[mod, b] = a
    return r
ref = net(sys.argv[1]); base = lambda c: re.sub(r'(XL|X\d+)$', '', c)
seq = lambda c: bool(re.match(r'(S?E?DFF|TLAT)', c))
print(f'DC: {sum(A[c] for c in ref.values()):.0f} cells {len(ref)} (flops/latches {sum(A[c] for c in ref.values() if seq(c)):.0f})')
for p in sys.argv[2:]:
    n = net(p); g = defaultdict(lambda: [0, 0.0]); dn = up = 0.0
    for k, c in n.items():
        i = k[1]
        if k in ref:
            d = A[c] - A[ref[k]]
            if d > 0: up += d; t = 'DC cell, now larger'
            elif d < 0: dn += d; t = 'DC cell, now smaller'
            else: t = 'DC cell, same size'
        elif 'PHC' in i: t = 'hold buffers'
        elif re.search(r'CTS|FE_USK|cts', i): t = 'clock tree'
        elif 'FE_' in i: t = 'new ' + re.sub(r'\d.*', '', i[i.index('FE_'):])
        else: t = 'other new'
        g[t][0] += 1; g[t][1] += A[c]
    gone = sum(A[ref[k]] for k in ref.keys() - n.keys())
    print(f'== {p}: std {sum(A[c] for c in n.values()):.0f} cells {len(n)} | upsizing +{up:.0f}, downsizing {dn:.0f}, removed DC cells -{gone:.0f}')
    for t, (q, a) in sorted(g.items(), key=lambda x: -x[1][1]): print(f'   {a:9.0f} {q:6d} {t}')
