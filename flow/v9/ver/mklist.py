"""mklist.py S PATTERNDIR SEED LEVEL -> writes $S/run/<tag>/list.<build>.all ; line format: see tb_ver.sv. Order is random, so every kind of run follows every other kind after a reset."""
import glob, os, random, sys
S, P, seed, level, W = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4], sys.argv[5]
r = random.Random(seed); corp = sorted(glob.glob(S + '/corpus/*.raw')); raw = sorted(glob.glob(S + '/raw/*.raw')); tgt = sorted(glob.glob(S + '/targets/*.raw')); new = sorted(glob.glob(W + '/new/*.raw'))
off = [P + '/IMG00_in.dat', P + '/IMG01_in.dat']; every = corp + raw + new + tgt * 3 + off * 20
gap = lambda: r.choice([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10]) + r.choice([0, 0, 16, 32, 64, 48])
def mixed(n):   # random protocol, any seam count; one run in six is cut off by the next reset
    o = []
    for k in range(n):
        o.append((r.choice(every), 8 + (k * 7) % 25, gap(), r.choice([1, 1, 2, 2, 3, 3, 4, 50]), r.choice([200, 1000, 1000, 5000, 9000]), r.randrange(1, 10**6), r.choice([0] * 3 + [r.randrange(20, 34000), r.choice([r.randrange(1, 6100), r.randrange(6000, 8000), r.randrange(26000, 34000)])])))
    return o
plain = lambda im, s=32: [(x, s, 0, 3, 1000, 1, 0) for x in im]
quick = level == 'quick'
L = {'base': plain(corp if quick else corp + raw + new) + [(o, s, 0, 3, 1000, 1, 0) for o in off for s in (range(8, 33, 4) if quick else range(8, 33))] + mixed(60 if quick else 300),
     'rnd': mixed(40 if quick else 200) + plain(r.sample(corp, 30 if quick else len(corp))),
     'xprop': mixed(12 if quick else 60) + plain(r.sample(corp, 20 if quick else 100)),
     'latch': mixed(10 if quick else 40) + plain(r.sample(corp, 10 if quick else 60)),
     'inj': [(x, r.randrange(12, 33), r.choice([0, 0, 0, 1, 8]), 3, 1000, r.randrange(1, 10**6), 0) for x in r.sample(corp + raw, 30 if quick else 200)],
     'cov': plain(corp) + mixed(150)}
# targets: images with the most replays, repeated violations, full queues and bank conflicts, and images that once showed a bug
for b in ('base', 'rnd', 'cov'): L[b] += plain(tgt)
L['xprop'] += plain(tgt if not quick else r.sample(tgt, min(12, len(tgt)))); L['inj'] += plain(r.sample(tgt, min(12, len(tgt))) if quick else tgt)
# reset cases. rst: a run is cut off at a chosen offset in a chosen state of the top FSM, then a complete run after a reset of 1 (mostly) or 2 edges. por: first run after power-on, one process per line
T = [S + '/raw/Tnoise.raw', off[0], S + '/raw/nat0413.raw', S + '/raw/Hhard.raw']; pairs = []
def pair(ab, drain=False): pairs.append([(r.choice(T), 8, r.choice([0, 0, 1]), 3, 1000, r.randrange(1, 10**6), ab), (r.choice(T), r.choice([8, 8, 9]), r.choice([0, 1, 16, 128, 129]), 1 if drain else r.choice([1, 1, 1, 2]), 1000, r.randrange(1, 10**6), 0)])
for st, w in ((2, 24), (3, 22), (4, 16), (5, 75), (1, 40), (7, 60)):          # drain, join, meet, backtrace, scan, output
    for k in (range(w) if not quick else range(24) if st == 2 else r.sample(range(w), 10)): pair(-((1 if st == 7 else r.choice([1, 2, 3]) if st != 2 else 2 + k % 2) * 10000 + k * 10 + st), st == 2)
for k in range(8):                                                                    # first cycles of the drain (bug 7 fired in the third), first, second and later passes
    for n in (1, 2, 3, 5): pair(-(n * 10000 + k * 10 + 2), True)
for _ in range(15 if quick else 100): pair(r.choice([r.randrange(1, 60), r.randrange(60, 6100), r.randrange(6000, 17000)]))
r.shuffle(pairs); open(f'{W}/list.rst', 'w').write(''.join(' '.join(map(str, x)) + '\n' for p in pairs for x in p))
for b, n in (('porx', 2 if quick else 8), ('porr', 4 if quick else 40)):
    open(f'{W}/list.{b}', 'w').write(''.join(f'{r.choice(T)} {r.randrange(8, 13)} {g} {e} 1000 {r.randrange(1, 10**6)} 0\n' for _ in range(n) for g in (0, 1, 16, 128, 129) for e in (1, 2, 3)))
fix = sorted(glob.glob(S + '/fixset/*.raw'))          # 3 seams: stale queue data written during the last trace (v7.2 before the fix)
for b in ('base', 'rnd', 'xprop'): L[b] += plain(fix, 3)
here = os.path.dirname(os.path.realpath(__file__))
dire = sorted(glob.glob(here + '/directed/*.raw')); strip = sorted(glob.glob(S + '/strip/[sr]*.raw'))   # exact ties at a window wall (the only reason of a replay); slabs of width 6 (craft2.py)
assert dire and strip, 'directed images missing'
L['base'] += plain(dire) + plain(r.sample(strip, 12) if quick else strip); L['rnd'] += plain(dire[:4] if quick else dire); L['xprop'] += plain(dire[:4] if quick else dire); L['inj'] += plain(r.sample(strip, 4 if quick else 20))
photo = sorted(glob.glob(S + '/photo/*.raw'))        # 149 real photos (/var/tmp/v7/P7SET.md)
if not photo: print('NOTE: no real photos in ' + S + '/photo')
L['base'] += plain(r.sample(photo, min(12, len(photo))) if quick else photo)
if not quick:
    for b in ('rnd', 'xprop'): L[b] += plain(r.sample(photo, min(40, len(photo))))
for b, l in L.items():
    r.shuffle(l); l.append((off[0], 8, 0, 3, 1000, 1, 0))
    open(f'{W}/list.{b}', 'w').write(''.join(' '.join(map(str, x)) + '\n' for x in l))
