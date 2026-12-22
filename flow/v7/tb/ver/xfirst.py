"""xfirst.py waves.vcd [regex] : signals that go from fully known to X, in order of time (first change only). Memories and macro internals are skipped."""
import re, sys
f = open(sys.argv[1], errors='replace'); pat = re.compile(sys.argv[2]) if len(sys.argv) > 2 else None
sc, name, t, known, seen, out = [], {}, 0, {}, set(), []
for ln in f:
    if ln.startswith('$scope'): sc.append(ln.split()[2])
    elif ln.startswith('$upscope'): sc.pop()
    elif ln.startswith('$var'):
        a = ln.split(); n = '.'.join(sc[1:] + [a[4]])
        if 'u_img' in n or 'u_wal' in n or 'u_ptr' in n: continue
        name.setdefault(a[3], n)
    elif ln[0] == '#': t = int(ln[1:])
    elif ln[0] in 'b01xz':
        if ln[0] == 'b': v, i = ln[1:].split()
        else: v, i = ln[0], ln[1:].strip()
        if i not in name: continue
        x = 'x' in v
        if x and known.get(i) and i not in seen: seen.add(i); out.append((t, name[i], v[-40:]))
        known[i] = not x
for t, n, v in [o for o in out if not pat or pat.search(o[1])][:60]: print(t, n, v)
