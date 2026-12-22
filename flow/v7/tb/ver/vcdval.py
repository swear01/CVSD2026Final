"""vcdval.py waves.vcd time regex : values of the matching signals at a time (ps)."""
import re, sys
sc, name, val = [], {}, {}; T = int(sys.argv[2]); pat = re.compile(sys.argv[3])
for ln in open(sys.argv[1], errors='replace'):
    if ln.startswith('$scope'): sc.append(ln.split()[2])
    elif ln.startswith('$upscope'): sc.pop()
    elif ln.startswith('$var'):
        a = ln.split(); n = '.'.join(sc[1:] + [a[4]])
        if pat.search(n): name.setdefault(a[3], []).append(n)
    elif ln[0] == '#':
        if int(ln[1:]) > T: break
    elif ln[0] == 'b': v, i = ln[1:].split(); val[i] = v
    elif ln[0] in '01xz': val[ln[1:].strip()] = ln[0]
for i in name:
    for n in name[i]: print(n, val.get(i))
