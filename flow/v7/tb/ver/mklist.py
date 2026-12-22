"""mklist.py S PATTERNDIR SEED LEVEL -> writes $S/run/<tag>/list.<build>.all ; line format: see tb_ver.sv. Order is random, so every kind of run follows every other kind after a reset."""
import glob, os, random, sys
S, P, seed, level, W = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4], sys.argv[5]
r = random.Random(seed); corp = sorted(glob.glob(S + '/corpus/*.raw')); raw = sorted(glob.glob(S + '/raw/*.raw')); new = sorted(glob.glob(W + '/new/*.raw'))
off = [P + '/IMG00_in.dat', P + '/IMG01_in.dat']; every = corp + raw + new + off * 20
gap = lambda: r.choice([0, 1, 2, 3, 4, 5, 6, 7]) + r.choice([0, 0, 16, 32, 64, 48])
def mixed(n):   # random protocol, any seam count; one run in six is cut off by the next reset
    o = []
    for k in range(n):
        o.append((r.choice(every), 8 + (k * 7) % 25, gap(), r.choice([2, 3, 3, 4, 7, 50]), r.choice([200, 1000, 1000, 5000, 9000]), r.randrange(1, 10**6), r.choice([0] * 5 + [r.randrange(20, 34000)])))
    return o
plain = lambda im, s=32: [(x, s, 0, 3, 1000, 1, 0) for x in im]
quick = level == 'quick'
L = {'base': plain(corp if quick else corp + raw + new) + [(o, s, 0, 3, 1000, 1, 0) for o in off for s in (range(8, 33, 4) if quick else range(8, 33))] + mixed(60 if quick else 300),
     'rnd': mixed(40 if quick else 200) + plain(r.sample(corp, 30 if quick else len(corp))),
     'xprop': mixed(12 if quick else 60) + plain(r.sample(corp, 20 if quick else 100)),
     'latch': mixed(10 if quick else 40) + plain(r.sample(corp, 10 if quick else 60)),
     'cov': plain(corp) + mixed(150)}
for b, l in L.items():
    r.shuffle(l); l.append((off[0], 8, 0, 3, 1000, 1, 0))
    open(f'{W}/list.{b}', 'w').write(''.join(' '.join(map(str, x)) + '\n' for x in l))
