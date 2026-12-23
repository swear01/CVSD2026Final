#!/usr/bin/env python3
"""qarc.py PERIOD FILE.sdf... : SRAM CLK->Q delays in an SDF. Exit 1 if one is above PERIOD - 0.010 (or no SRAM delay is found).
If a delay is longer than the period, VCS cancels the read data silently (no violation) and PrimeTime does not see it. Optional ABOVE=1.545 lists every output above that value."""
import re,sys,os
P=float(sys.argv[1]); ab=float(os.environ.get('ABOVE',P-0.010)); bad=0
for f in sys.argv[2:]:
    ct='';inst='';b=[]
    for l in open(f):
        m=re.search(r'\(CELLTYPE\s+"([^"]+)"',l)
        if m: ct=m[1]; continue
        m=re.search(r'\(INSTANCE\s+([^)\s]*)',l)
        if m: inst=m[1]; continue
        if 'sram' in ct.lower() and 'IOPATH' in l:
            q=re.search(r'\b(Q\S*)\s+(.*)',l)
            v=[float(x) for x in re.findall(r'\d*\.\d+',q[2])]
            if v: b.append((max(v),inst,q[1],q[2].strip().rstrip(')')+')'))
    b.sort(reverse=True); ok=len(b)==256 and b[0][0]<=P-0.010+1e-9; bad|=not ok
    print(f"{'OK  ' if ok else 'FAIL'} {f}: outputs {len(b)}, max {b[0][0] if b else '-'}, limit {P-0.010:.3f} at {P}, above {ab}: {sum(x[0]>ab for x in b)}")
    for x in b:
        if x[0]>ab: print('   %.3f %s %s %s'%x)
sys.exit(bad)
