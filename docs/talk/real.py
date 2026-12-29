"""python3 -I real.py <dir>: writes real.js, the measured data that talk.js replays. Only needed again if the data changes.
<dir> holds: new_IMG00.log, new_IMG01.log  RTL simulation of the submitted chip (v16) with a monitor: "I cycle row slab out" for each image read,
                                           "SEAM left shorter F G x : d0..d127" for each seam (F, G: masks of the slabs computed for the next image),
                                           "REPLAY ..." after a failed border check
             old_IMG00.log                 the same for version 6: "R cycle row slab state pass"; old_S.log: its states, "S cycle state row pass"
             photos/*.raw, old.txt, new.txt   the 149 test photos (188 x 128, grey) and the cycles of both chips on each
             tune.l, valid.l       the training set (75) and the test set (74): the split fixed on Dec. 23, 04:18, before this design
             hard/f*.raw           generated test images with many ties
             v16.json, x204_mac.txt, ends.json   places of the cells and the SRAMs, and of the endpoints that were too slow (positions only)"""
import base64, collections, io, json, pathlib, random, re, sys
from PIL import Image
D = pathlib.Path(sys.argv[1]); R = {}

def pack(reads):                              # 16 bits per read: 6 bits cycles since the last one, 7 bits row, 3 bits slab. 63: wait 62 cycles, no read
    o = bytearray(); last = 0
    for c, r, s in reads:
        while c - last > 62: o += (63 << 10).to_bytes(2, 'little'); last += 62
        o += ((c - last) << 10 | r << 3 | s).to_bytes(2, 'little'); last = c
    return base64.b64encode(o).decode()

def new(n):
    reads, seams, again, last, first = [], [], [], 0, 0
    for l in open(D / f'new_IMG0{n}.log'):
        f = l.split()
        if l.startswith('I '):
            last = int(f[1])
            if f[4] == '0': reads.append((last, int(f[2]), int(f[3])))
            else: first = first or last      # a read for the output
        if l.startswith('SEAM '): seams.append([last, int(f[2]), int(f[3]), int(f[4])])      # cycle, the slab that gets shorter, F, G
        if l.startswith('REPLAY '): again.append(len(seams))                                   # the image (seams removed) whose check failed
    seams[-1][0] = first      # the last one is logged late, during the output
    return reads, seams, again
r0, s0, a0 = new(0); r1, s1, a1 = new(1)
old = [tuple(map(int, l.split()[1:4])) for l in open(D / 'old_IMG00.log') if l.startswith('R ') and l.split()[4] == '2']
st = [tuple(map(int, l.split()[1:5])) for l in open(D / 'old_S.log') if l.startswith('S ')]
olds = [next(c for c, s, _, p in st if p == k and s in (2, 1)) for k in range(1, 33)]             # a seam is out when the next pass starts
R['race'] = dict(new=pack(r0), newSeams=[s[0] for s in s0], newEnd=28124, newReads=len(r0), old=pack(old), oldSeams=olds, oldEnd=42894, oldReads=len(old))
R['passes'] = [[s[1:] for s in s0], [s[1:] for s in s1]]; R['again'] = [a0, a1]

cells = json.load(open(D / 'v16.json')); W, H = 2301.84, 1521.51; mac = {}; U = lambda v: round(v / W * 1000)       # places in 1/1000 of the die width
for l in open(D / 'x204_mac.txt'): n, _, x, y = l.split(); mac[n] = [U(float(x)), U(float(y))]
R['die'] = [[1000, U(H)], [U(1726.38), U(2020.48)]]; R['size'] = [118, 98]; R['sram'] = [[k[:3], U(v[1]), U(v[2]), *mac[k]] for k, v in cells.items() if v[0].startswith('sram')]
bx, by = 144, 95; cnt = collections.defaultdict(collections.Counter)      # logic density with 16 um bins, one character per bin: group * 8 + density
for k, v in cells.items():
    if v[0].startswith(('sram', 'FILL')): continue
    g = {'u_dp': 0, 'u_bt': 1}.get(k.split('/')[0], 2); cnt[min(by - 1, int(v[2] / H * by)), min(bx - 1, int(v[1] / W * bx))][g] += 1
top = sorted(sum(c.values()) for c in cnt.values())[int(len(cnt) * .9)]
R['logic'] = [bx, by, ''.join(chr(48 + (cnt[y, x].most_common(1)[0][0] * 8 + min(7, 1 + sum(cnt[y, x].values()) * 6 // top))) if cnt[y, x] else '.' for y in range(by) for x in range(bx))]
R['ends'] = [[[U(p[0]), U(p[1])] for p in sorted(e, key=lambda p: p[2])] for e in json.load(open(D / 'ends.json'))]

cyc = lambda f: {l.split()[0]: int(re.search(r'cycles=\s*(\d+)', l)[1]) + 1 for l in open(D / f)}    # this bench counts one cycle less than the course's
o, n = cyc('old.txt'), cyc('new.txt'); assert len(o) == len(n) == 149
R['gain'] = dict(mean=round(1 - sum(n.values()) / sum(o.values()), 4), least=round(min(1 - n[k] / o[k] for k in o), 4), most=round(max(1 - n[k] / o[k] for k in o), 4))
names = sorted(k for k in o if not k.startswith('p7w')); random.Random(5).shuffle(names); assert len(names) == 128     # the Wikimedia photos are not shown: they need a credit each
Z = (94, 64); sheet = Image.new('L', (16 * Z[0], 8 * Z[1]))
for i, k in enumerate(names): sheet.paste(Image.frombytes('L', (188, 128), (D / 'photos' / (k + '.raw')).read_bytes()).resize(Z, Image.LANCZOS), (i % 16 * Z[0], i // 16 * Z[1]))
b = io.BytesIO(); sheet.save(b, 'WEBP', quality=62, method=6); S = {s: [pathlib.PurePath(l.strip()).stem for l in open(D / f'{f}.l')] for s, f in (('train', 'tune'), ('test', 'valid'))}; assert sorted(S['train'] + S['test']) == sorted(o) and len(S['train']) == 75
R['sets'] = {s: [[names.index(k) if k in names else -1, round(100 * (1 - n[k] / o[k]), 1)] for k in v] for s, v in S.items()}      # each photo: its place in PHOTOS (-1: not shown), the cycles saved in %
hard = '1272 4463 8163 7407 66190 11279 14723 8367 431 9583 3000 7055 6115 69420 7727 345 8975 5059 10824 14863 1535 9955 13775 3971'.split(); h = Image.new('L', (6 * 188, 4 * 128))
for i, k in enumerate(hard): h.paste(Image.frombytes('L', (188, 128), (D / 'hard' / f'f{k}.raw').read_bytes()), (i % 6 * 188, i // 6 * 128))
b2 = io.BytesIO(); h.save(b2, 'WEBP', quality=30, method=6)
out = pathlib.Path(__file__).with_name('real.js')
out.write_text('// Measured data, written by real.py: simulation of the submitted chip and of version 6, and places on the chip.\nwindow.REAL = {\n' + ',\n'.join(f'{k}: {json.dumps(v, separators=(",", ":"))}' for k, v in R.items()) + '};\nwindow.PHOTOS = "data:image/webp;base64,' + base64.b64encode(b.getvalue()).decode() + '";\nwindow.HARD = "data:image/webp;base64,' + base64.b64encode(b2.getvalue()).decode() + '";\n')
print(out.stat().st_size, len(b.getvalue()), len(b2.getvalue()), R['gain'], R['again'], olds[-1], R['race']['newSeams'][-1], R['race']['newReads'], R['race']['oldReads'], [len(e) for e in R['ends']])
