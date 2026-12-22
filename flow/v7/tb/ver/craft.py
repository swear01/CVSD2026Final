"""craft.py DIR: hand-made 188x128 images that force what random images rarely give: all seams in one slab until it is 6 wide (each slab 0..7), narrow slabs with wandering seams,
seams on the wrap edge, full-range costs. Deterministic."""
import random, sys
H, W = 128, 188; out = sys.argv[1]
def save(n, f):
    b = bytearray()
    for i in range(H):
        for j in range(W): b.append(f(i, j) & 255)
    open(f'{out}/H{n}.raw', 'wb').write(b)
hard = lambda i, j: 255 * (j // 2 % 2)                               # every column costs 255 per row
for s in range(8):
    a, b = 24 * s, min(24 * s + 23, W - 1)
    save(f'flat{s}', lambda i, j: 90 if a <= j <= b else hard(i, j))
    r = random.Random(s); save(f'noise{s}', lambda i, j: 90 + r.randrange(4) if a <= j <= b else hard(i, j))
    r = random.Random(50 + s); save(f'two{s}', lambda i, j: 90 + r.randrange(3) if a - 4 <= j <= a + 9 or b - 5 <= j <= b + 4 else hard(i, j))   # both walls of the slab
    r = random.Random(90 + s); save(f'half{s}', lambda i, j: (90 + r.randrange(3) if a <= j <= b else hard(i, j)) if i >= 64 else (90 + r.randrange(3) if a - 20 <= j <= b + 20 else hard(i, j)))
for k, rnd in enumerate((1, 4, 40)):
    r = random.Random(k); save(f'wrap{k}', lambda i, j: 90 + r.randrange(rnd) if j < 5 or j > W - 6 else hard(i, j))
    r = random.Random(k + 9); save(f'last{k}', lambda i, j: 90 + r.randrange(rnd) if j > W - 18 else hard(i, j))
for k in range(8):                                                   # one fast diagonal per image, start column and direction vary: far from any slab, shift only
    r = random.Random(k); c = 10 + 23 * k; d = 1 if c < W / 2 else -1
    save(f'diag{k}', lambda i, j: 90 if abs(j - (c + d * i * (3 + k % 2) // 4)) < 2 + k % 3 else hard(i, j))
save('zero', lambda i, j: 0); save('ones', lambda i, j: 255); save('hard', hard); save('chk', lambda i, j: 255 * ((i + j) % 2)); save('alt4', lambda i, j: 255 * ((j // 2 + i) % 2)); save('ramp', lambda i, j: j)
