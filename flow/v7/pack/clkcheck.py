#!/usr/bin/env python3
"""clkcheck.py --net SCE_pr.v --log apr.out [--log parent/apr.out ...] [--ck out/ck_cts.txt] [--clk i_clk] [--sram sram_1024x8_t13] [--json FILE]
Clock step of one layout, read from the final netlist and the APR logs (apr.out and the apr.log beside it), for the package gate and the report.
MODE none = no clock cell changed by hand, pair = one inverter pair in series per SRAM CLK pin, swap = cells swapped or re-tapped by hand (not for submission). Cells that differ from the list after CTS are listed; they pass only when the snapshots prove that optDesign itself changed them. Exit 0 for none and pair when every check holds, else 1."""
import argparse, collections, json, re, sys
from pathlib import Path
P = argparse.ArgumentParser(); P.add_argument('--net', required=True); P.add_argument('--log', action='append', default=[]); P.add_argument('--tree', action='store_true', help='print only the clock cells of the netlist'); P.add_argument('--ck')
P.add_argument('--top', default='SCE'); P.add_argument('--clk', default='i_clk'); P.add_argument('--sram', default='sram_1024x8_t13'); P.add_argument('--json'); A = P.parse_args()
ID = r'(?:\\\S+|[A-Za-z_][\w$]*)'; mods = {}
for m in re.findall(r'^\s*module\s+(.*?)^\s*endmodule', re.sub(r'//.*', '', Path(A.net).read_text()), re.M | re.S):
    name = re.match(ID, m)[0]; body = m.split(';', 1)[1]; inst = {}
    for c, i, b in re.findall(rf'^\s*({ID})\s+({ID})\s*\(\s*(\..*?)\)\s*;', body, re.S | re.M):
        inst[i.lstrip('\\')] = (c, {p: re.sub(r'\s+', '', n) for p, n in re.findall(r'\.(\w+)\s*\(\s*(.*?)\s*\)(?=\s*,|\s*$)', b, re.S)})
    mods[name] = (inst, [(re.sub(r'\s', '', a), re.sub(r'\s', '', b)) for a, b in re.findall(r'^\s*assign\s+(.*?)=(.*?);', body, re.M | re.S)])
# flat nets by union-find over hierarchical ports and assigns
up = {}
def root(x):
    while up.setdefault(x, x) != x: up[x] = up[up[x]]; x = up[x]
    return x
cells = {}
def walk(mod, path):
    inst, asg = mods[mod]
    for a, b in asg: up[root((path, a))] = root((path, b))
    for i, (c, pins) in inst.items():
        q = f'{path}/{i}' if path else i
        if c in mods:
            for p, n in pins.items():
                if n and not re.search(r'[{:]', n): up[root((q, p))] = root((path, n))
            walk(c, q)
        else: cells[q] = (c, {p: (path, n) for p, n in pins.items() if n})
walk(A.top, '')
OUT = {'Y', 'ECK', 'Q', 'QN', 'S', 'CO'}; loads, drv = collections.defaultdict(list), {}
for q, (c, pins) in cells.items():
    for p, n in pins.items():
        if p in OUT and c != A.sram: drv[root(n)] = (q, c)
        else: loads[root(n)].append((q, p, c))
CK = {'CK', 'CLK', 'CKN'}; INV = re.compile(r'(CLKINV|INV)X'); BUF = re.compile(r'(CLKBUF|BUF|DLY\d)X'); ICG = re.compile(r'TLATN')
INS = re.compile(r'(^|/)V7_PAIR_\d+_[AB]$'); NOR = re.compile(r'NOR2X'); tied = lambda q: root(cells[q][1].get('A')) == root(cells[q][1].get('B'))  # NOR2 as an inverter (Q129): both inputs on one net
isinv = lambda q, c: bool(INV.match(c) or NOR.match(c) and tied(q)); one = lambda n: len({(q, c) for q, _, c in loads[n]}) == 1
tree, seen, bad, todo = {}, set(), [], [root(('', A.clk))]
while todo:
    n = todo.pop()
    if n in seen: continue
    seen.add(n)
    for q, p, c in loads[n]:
        if p in CK and not ICG.match(c): continue
        if (ICG.match(c) and p == 'CK') or (p == 'A' and (INV.match(c) or BUF.match(c))) or (NOR.match(c) and INS.search(q) and tied(q)):
            if q in tree: continue
            tree[q] = c; o = [v for k, v in cells[q][1].items() if k in ('Y', 'ECK')]
            if not o or not loads[root(o[0])]: bad.append(f'clock cell without a load: {q} {c}')
            else: todo.append(root(o[0]))
        else: bad.append(f'clock net ends at {q} {c}/{p}')
if A.tree: print(json.dumps(tree)); sys.exit()
if not A.log: sys.exit('--log is missing')
sram = sorted(q for q, (c, _) in cells.items() if c == A.sram); pairs = {}
for s in sram:
    n = root(cells[s][1]['CLK'])
    if n not in seen: bad.append(f'{s}/CLK is not on the clock tree')
    b = drv.get(n)
    if not b or not isinv(*b) or len(loads[n]) != 1: continue
    m = root(cells[b[0]][1]['A']); a = drv.get(m)
    if a and INV.match(a[1]) and one(m): pairs[s] = (a, b)
# apr.out has our own messages, apr.log next to it has every Innovus command (<CMD>), also when a script prints nothing
import glob, os
files = sorted({f for a in A.log for f in [a] + [x for x in glob.glob(os.path.join(os.path.dirname(a) or '.', 'apr.*')) if re.search(r'/apr\.(out|log(?!v))', x)]}); log = [l for f in files for l in Path(f).read_text(errors='replace').splitlines()]
cmd = [re.sub(r'[{}\\]', '', l[6:]).split() for l in log if re.match(r'<CMD> (ecoChangeCell|ecoAddRepeater|ecoDeleteRepeater|addInst|deleteInst|attachTerm|detachTerm)\b', l)]
# bulk edits do not name their cells: any of them fails and has to be looked at
BULK = re.compile(r'<CMD> (ecoSwap\w*|swapCell\w*|loadECO|ecoDefIn|ecoOaDesign|ecoDesign|ecoRemap\w*|delete(Buffer|Clock)Tree|addBufferTree|bufferTree\w*|source .*eco)\b', re.I)
def clockhand(c):
    if c[0] in ('attachTerm', 'detachTerm'):
        q, p = (c + ['', ''])[1:3]
        if INS.search(q) or p == 'CLK' and cells.get(q, ('',))[0] == A.sram: return False   # insertion of the pairs: checked in the netlist
        return q in tree or p in CK
    q = c[c.index('-inst') + 1] if '-inst' in c else ' '.join(c)
    return c[0] != 'addInst' and (q in tree or bool(re.search(r'(^|/)CTS_|V7_PAIR', q))) or c[0] == 'addInst' and q in tree and not INS.search(q)
hand = sorted({' '.join(c) for c in cmd if clockhand(c)} | {l[6:126] for l in log if BULK.match(l)})
swaps = [l for l in log if re.match(r'V7 DUTY swap |V7 SPOT MOVED ', l)] + [l for l in log if re.match(r'V7 ICVFIX .* (CLK\w+|INVX\w+|TLAT\w+) -> ', l)]
pl = sorted({l for l in log if re.match(r'V7 PAIR ', l)}); inserted = [q for q in tree if INS.search(q)]; changed = []
if A.ck and Path(A.ck).exists():
    was = dict(l.replace('\\', '').split()[:2] for l in Path(A.ck).read_text().splitlines() if l.strip()); now = {q: c for q, c in tree.items()}
    changed = [f'{q}: {c} -> {now.get(q, "not in the tree")}' for q, c in sorted(was.items()) if now.get(q) != c] + [f'{q}: new {c}' for q, c in sorted(now.items()) if q not in was]
if not any(l.startswith('<CMD> ') for l in log): bad.append('no Innovus command log (apr.log) next to the given logs')
if hand and not swaps: swaps = ['command: ' + h for h in hand]
tool = []
if changed and not hand and not swaps:
    # the tool's own optimisation may change clock cells (TA #989258, #989675, #994572; LAYOUT.md rule 2; rule checker 12/23 05:12). Proof by snapshots of this run: the tree may change only between
    # the list after CTS and st_ctsopt.v (optDesign -postCTS in the log) and between st_route.v and st_pr.v (optDesign -postRoute); all other steps must leave it equal, and the
    # command logs hold no hand command on a clock cell. Anything else stays a failure.
    import subprocess
    tr = lambda f: json.loads(subprocess.run([sys.executable, '-I', __file__, '--net', f, '--clk', A.clk, '--sram', A.sram, '--top', A.top, '--tree'], stdout=subprocess.PIPE, check=True).stdout.decode())
    o = os.path.dirname(A.net); snap = {k: tr(f'{o}/st_{k}.v') for k in ('ctsopt', 'route', 'pr') if os.path.exists(f'{o}/st_{k}.v')}; n = {k: sum(l.startswith(f'<CMD> optDesign -{k}') for l in log) for k in ('postCTS', 'postRoute')}
    same = lambda c, d: re.sub(r'X\d+$', '', c) == re.sub(r'X\d+$', '', d); s0 = snap.get('ctsopt', was)
    if 'route' in snap and 'pr' in snap and (s0 == was or n['postCTS']) and snap['route'] == s0 and (snap['pr'] == s0 or n['postRoute']) and snap['pr'] == tree:
        other = [q for q, c in was.items() if q in tree and not same(c, tree[q])]
        if other: bad.append(f'{len(other)} clock cells changed to another cell family, look at them: {other[:3]}')
        p = [q for q in was if INS.search(q) and tree.get(q) != was[q]]
        if p: bad.append(f'{len(p)} pair cells changed by the tool: ' + ', '.join(f'{q} {was[q]} -> {tree.get(q)}' for q in p[:32]))
        tool, changed = changed, []; print(f'V7 CLKTOOL {len(tool)} clock cells changed by the optimiser itself (after CTS {sum(s0.get(q) != c for q, c in was.items())}, after routing {sum(snap["pr"].get(q) != c for q, c in s0.items())}; optDesign -postCTS {n["postCTS"]}, -postRoute {n["postRoute"]} commands): resized {sum(q in tree and c != tree[q] for q, c in was.items())}, new {sum(q not in was for q in tree)}, gone {sum(q not in tree for q in was)}')
mode = 'swap' if swaps else 'pair' if pl or inserted else 'none'
if mode == 'pair':
    t = {(a[1], b[1]) for a, b in pairs.values()}; u = {tuple(x) for l in pl for x in re.findall(r'^V7 PAIR \d+ pairs (\w+) -> (\w+) inserted', l)}
    if len(pairs) != len(sram): bad.append(f'only {len(pairs)} of {len(sram)} SRAM clock pins have their own pair')
    if t != u: bad.append(f'pair cells {sorted(t)}, inserted {sorted(u)}')
    if len(inserted) != 2 * len(sram): bad.append(f'{len(inserted)} inserted cells for {len(sram)} SRAMs')
    if {x[0] for p in pairs.values() for x in p} != set(inserted): bad.append('the pairs at the SRAMs are not the inserted cells')
if mode != 'swap' and changed: bad.append(f'{len(changed)} clock cells differ from the list after CTS')
if mode == 'pair' and not (A.ck and Path(A.ck).exists()): bad.append('no clock instance list after CTS')
if not any(re.match(r'V7 STAGE cts|<CMD> clock_opt_design', l) for l in log): bad.append('no log contains the clock tree synthesis: give the logs of the layouts it was branched from')
k = collections.Counter(tree.values()); print(f'V7 CLKCHECK mode {mode} clock cells {len(tree)} SRAMs {len(sram)} own pairs {len(pairs)} hand changes {len(swaps)} changed since CTS {len(changed) + len(tool) if A.ck and Path(A.ck).exists() else "no list"}'); print('  ' + ', '.join(f'{c} {n}' for c, n in sorted(k.items())))
for l in swaps + (changed or tool)[:20]: print('  ' + l)
for b in bad[:20]: print('  BAD ' + b)
if A.json: Path(A.json).write_text(json.dumps({'mode': mode, 'cells': len(tree), 'pairs': len(pairs), 'srams': len(sram), 'types': sorted({(a[1], b[1]) for a, b in pairs.values()}) if mode == 'pair' else [], 'swaps': swaps, 'how': pl, 'tool': len(tool), 'toolnew': sum(q not in was for q in tree) if tool else 0, 'toolgone': sum(q not in tree for q in was) if tool else 0, 'bad': bad, 'tree': tree}, indent=1))
ok = mode != 'swap' and not bad; print('CLKCHECK', 'PASS' if ok else 'FAIL'); sys.exit(not ok)
