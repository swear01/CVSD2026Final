"""covlist.py URGDIR module... : uncovered conditions and lines, lanes folded (n x expression => values)."""
import collections, re, sys
t = open(sys.argv[1] + '/modinfo.txt', errors='replace').read()
for m in sys.argv[2:]:
    c = collections.Counter(); cur = ''; line = '?'; on = False
    for l in t.split('\n'):
        h = re.match(r'(?:Module|.*Module self-instance)\s*:\s*(\S+)', l)
        if h: on = h.group(1).split('.')[0] == m
        if not on: continue
        q = re.match(r'\s*LINE\s+(\d+)', l); line = q.group(1) if q else line
        if 'EXPRESSION' in l: cur = l.split('EXPRESSION', 1)[1].strip()[:230]
        if 'Not Covered' in l and 'Status' not in l: c[(line, re.sub(r'\[\(?\d[^\]]*\]', '[#]', cur), re.sub('Not Covered.*', '', l).split().__str__())] += 1
        if re.match(r'\s*\d+\s+0/1\s', l): c[(l.split()[0], 'LINE NOT EXECUTED ' + l.strip()[:120], '')] += 1
    print('#####', m)
    for (n, e, v), k in sorted(c.items(), key=lambda x: int(x[0][0]) if x[0][0].isdigit() else 0): print(f'{k:3d} x line {n}: {e} => {v}')
