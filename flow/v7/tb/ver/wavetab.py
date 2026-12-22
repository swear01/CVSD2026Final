"""wavetab.py waves.vcd clk_period_ps sig sig ... : one row per clock cycle (sampled just before the rising edge)."""
import sys
f, per, sig = sys.argv[1], int(sys.argv[2]), sys.argv[3:]; sc, name, val = [], {}, {}; nxt = None; print('t/' + str(per), *sig)
def h(v):
    if v is None: return '-'
    return v if 'x' in v or 'z' in v else format(int(v, 2), 'x')
for ln in open(f, errors='replace'):
    if ln.startswith('$scope'): sc.append(ln.split()[2])
    elif ln.startswith('$upscope'): sc.pop()
    elif ln.startswith('$var'):
        a = ln.split(); n = '.'.join(sc[1:] + [a[4]])
        for s in sig:
            if n == 'u_SCE.' + s: name.setdefault(a[3], []).append(s)
    elif ln[0] == '#':
        t = int(ln[1:]); nxt = nxt or (t // per + 1) * per
        while t >= nxt: print(nxt // per, *[h(val.get(s)) for s in sig]); nxt += per
    elif ln[0] == 'b':
        v, i = ln[1:].split()
        for s in name.get(i, []): val[s] = v
    elif ln[0] in '01xz':
        for s in name.get(ln[1:].strip(), []): val[s] = ln[0]
