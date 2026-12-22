"""rtlfiles.py DIR PREFER...: files of DIR needed by module SCE; a module defined twice is taken from the first PREFER file that has it, else the first file by name."""
import glob, re, sys
d, pref = sys.argv[1], sys.argv[2:]
strip = lambda t: re.sub(r'//.*|/\*.*?\*/', '', t)
fs = sorted(glob.glob(d + '/*.v') + glob.glob(d + '/*.sv'), key=lambda f: (min([i for i, p in enumerate(pref) if f.endswith('/' + p)] + [99]), f))
txt = {f: strip(open(f).read()) for f in fs}; where = {}
for f in fs:
    for m in re.findall(r'\bmodule\s+(\w+)', txt[f]): where.setdefault(m, []).append(f)
todo, use = ['SCE'], []
while todo:
    m = todo.pop(0)
    if m not in where: sys.exit(f'module {m} not found in {d}')
    f = next((x for x in where[m] if x in use), where[m][0])
    if f in use: continue
    use.append(f)
    for w in where:
        if any(w in re.findall(r'\bmodule\s+(\w+)', txt[u]) for u in use): continue
        if re.search(r'\b' + w + r'\s*(#\s*\(.*?\)\s*)?\w+\s*\(', txt[f], re.S): todo.append(w)
print(' '.join(use))
