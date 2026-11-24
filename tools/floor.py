#!/usr/bin/env python3
"""Min-drive-equivalent ("structure") area of a DC netlist and of Innovus summaryReports.
usage: floor.py netlist.v rpt [rpt...]   (reports also supply the unit areas)
ponytail: unit areas come from cells seen in the reports; a function whose smallest drive never appears keeps its smallest seen drive."""
import re, sys, collections
C = collections.Counter

def rpt(p):
    cnt, on = C(), False
    unit = {}
    for l in open(p):
        if 'Cell Type' in l and 'Instance Count' in l: on = True; continue
        m = re.match(r'\s+(\w+)\s+(\d+)\s+([\d.]+)\s*$', l)
        if on and m:
            cnt[m[1]] += int(m[2])
            if int(m[2]): unit[m[1]] = float(m[3]) / int(m[2])
        elif on and l.strip() and '--' not in l: break
    return cnt, unit

def split(r):
    m = re.match(r'(.*?)X(\d+|L)$', r)
    return (m[1], 0.5 if m[2] == 'L' else int(m[2])) if m else (r, 1)

FLOPMAP = {'DFFHQ': 'DFFQ'}   # high-speed flop -> plain flop at min drive
def base(f):
    f = FLOPMAP.get(f, f)
    return re.sub(r'^CLK(?=INV|BUF)', '', f)

units = dict((a, float(b)) for a, b in (l.split() for l in open(__file__.rsplit('/', 1)[0] + '/cell_area.txt')))   # slow.lib areas (tools/cell_area.txt)
cols = []
for p in sys.argv[2:]:
    c, u = rpt(p)
    cols.append((p.split('/')[-3] if p.count('/') > 2 else p.split('/')[0], c))
v = open(sys.argv[1]).read()
c = C(re.findall(r'^\s*([A-Z][A-Z0-9]*X(?:\d+|L))\s+\S+\s*\(', v, re.M))
cols.insert(0, ('DC', c))
minu = {}
for r, a in units.items():
    f, d = split(r); f = base(f)
    if f not in minu or a < minu[f]: minu[f] = a

def grp(r):
    if r.startswith(('FILL', 'ANTENNA')): return None
    if re.match(r'CLK(BUF|INV)|BUF|INV', r): return 'buf/inv'
    if 'TLATNCA' in r: return 'icg'
    if 'TLAT' in r: return 'latch'
    if 'DFF' in r: return 'flop'
    return 'logic'
print(f'{"":8s}' + ''.join(f'{n:>10s}: cnt   actual  min-drv  premium' for n, _ in cols))
miss = sorted({r for _, c in cols for r in c if r not in units and grp(r)})
if miss: sys.exit(f'floor.py: no unit area for {miss}; add them to units (lib area)')   # unknown cells used to score 0 silently
tot = [[0, 0, 0] for _ in cols]
for g in ('flop', 'latch', 'icg', 'logic', 'buf/inv'):
    s = f'{g:8s}'
    for i, (n, c) in enumerate(cols):
        k = sum(c[r] for r in c if grp(r) == g)
        a = sum(c[r] * units.get(r, 0) for r in c if grp(r) == g)
        m = sum(c[r] * minu.get(base(split(r)[0]), units.get(r, 0)) for r in c if grp(r) == g)
        tot[i][0] += k; tot[i][1] += a; tot[i][2] += m
        s += f'{k:15d} {a:8.0f} {m:8.0f} {a-m:8.0f}'
    print(s)
print(f'{"total":8s}' + ''.join(f'{k:15d} {a:8.0f} {m:8.0f} {a-m:8.0f}' for k, a, m in tot))
