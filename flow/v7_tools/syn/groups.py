#!/usr/bin/env python3
"""groups.py Report/ends.rpt [n]: violating endpoints by register bus (worst slack, count), indices folded."""
import re, sys
from collections import defaultdict
d = defaultdict(lambda: [9.0, 0, 0.0])
for l in open(sys.argv[1]):
    m = re.match(r'\s*(\S+)\s+\(.*?\)\s+.*?(-\d+\.\d+)\s*$', l)
    if m:
        k = re.sub(r'\d+', '#', m[1]); s = float(m[2]); d[k][0] = min(d[k][0], s); d[k][1] += 1; d[k][2] += s
for k, v in sorted(d.items(), key=lambda x: x[1][0])[:int(sys.argv[2]) if len(sys.argv) > 2 else 30]:
    print(f'{v[0]:6.2f} n {v[1]:4d} tns {v[2]:8.1f} {k}')
