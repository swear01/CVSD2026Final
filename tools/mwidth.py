"""Exactness check for the narrow M line (MW bits) against the golden model.
norm 'prev': subtract min of stored row i-1 (reference only: the RTL has no pipeline slack for it).
norm 'lag2': what the RTL does: row i is stored as min(CAP, best - d_i), d_i = max(0, m_{i-2} - d_{i-1}),
  m_r = min of the stored row r (column 0 stored without its |R-L| term, as in the RTL), d_1 = d_2 = 0.
Usage: python3 final/tools/mwidth.py [bits=11] [norm=lag2]"""
import sys, random, pathlib
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "model"))
from sce import load, PAT, H, W0, one_seam


def seam_sat(img, bits, norm):
    w = len(img[0]); CAP = (1 << bits) - 1
    S = [0] * w; czp = 0          # stored row i-1 (col 0 without its cz) and that row's cz
    ms = {0: 0}; d = {1: 0, 2: 0}; back = [[0] * w]; mx = 0; dmax = 0; ibits = 0
    for i in range(1, H):
        r, u = img[i], img[i - 1]
        if norm == 'prev':
            sub = min(S) if i > 1 else 0
        else:
            if i not in d: d[i] = max(0, ms[i - 2] - d[i - 1])
            sub = d[i]
        Mp = S[:]; Mp[0] += czp
        cz = abs(r[1] - r[w - 1])
        nM, nb = [0] * w, [0] * w
        for j in range(w):
            L, R, U = r[j - 1], r[(j + 1) % w], u[j]; cu = abs(R - L)
            best, dd = Mp[j] + cu, 0
            if j > 0:
                c = Mp[j - 1] + cu + abs(U - L)
                if c < best: best, dd = c, -1
            if j < w - 1:
                c = Mp[j + 1] + cu + abs(U - R)
                if c < best: best, dd = c, 1
            ibits = max(ibits, best.bit_length())
            if j == 0: best -= cz
            nM[j], nb[j] = best, dd
        nM = [min(CAP, v - sub) for v in nM]
        assert min(nM) >= 0
        S = nM; czp = cz; ms[i] = min(S); dmax = max(dmax, sub); mx = max(mx, max(S)); back.append(nb)
    T = S[:]; T[0] += czp
    j = T.index(min(T)); s = [0] * H
    for i in range(H - 1, -1, -1): s[i] = j; j += back[i][j]
    return s, mx, dmax, ibits


def run(name, px, bits, norm):
    img = [px[i * W0:(i + 1) * W0] for i in range(H)]; ok = True; mx = dm = ib = 0
    for k in range(32):
        g = one_seam(img); s, m, dmax, ibits = seam_sat(img, bits, norm); ok &= (s == g)
        mx = max(mx, m); dm = max(dm, dmax); ib = max(ib, ibits)
        for i in range(H): del img[i][g[i]]
    print(name, "bits", bits, norm, "exact" if ok else "MISMATCH", "maxS", mx, "max_d", dm, "sum_bits", ib, flush=True)
    return ok


def images():
    imgs = {n: load(PAT / f"{n}_in.dat") for n in ["IMG00", "IMG01"]}
    random.seed(1); imgs["noise"] = [random.randrange(256) for _ in range(H * W0)]
    imgs["stripes"] = [(255 if (c // 2) % 2 else 0) for r in range(H) for c in range(W0)]
    for s in (11, 12, 13): random.seed(s); imgs[f"bin{s}"] = [random.choice((0, 255)) for _ in range(H * W0)]
    random.seed(21); imgs["mix"] = [random.choice((0, 255, random.randrange(256))) for _ in range(H * W0)]
    imgs["checker"] = [255 * ((r + c) % 2) for r in range(H) for c in range(W0)]
    return imgs


if __name__ == "__main__":
    bits = int(sys.argv[1]) if len(sys.argv) > 1 else 11
    norm = sys.argv[2] if len(sys.argv) > 2 else 'lag2'
    ok = all([run(n, px, bits, norm) for n, px in images().items()])
    sys.exit(0 if ok else 1)
