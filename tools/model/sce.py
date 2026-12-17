#!/usr/bin/env python3
"""Bit-exact golden model of the SCE final project (forward-energy seam carving).

usage: python3 sce.py            -> checks all public patterns against 00_TB/PATTERN
Spec reading confirmed by these checks:
  - word = 4 pixels, MSB byte is the leftmost pixel
  - costs use |a-b|, columns wrap only for the cost neighbours (U/L/R pixels)
  - DP tie priority U, L, R; backtrace start = leftmost minimum of the bottom row
"""
import pathlib, sys

H, W0 = 128, 188
PAT = pathlib.Path(__file__).resolve().parents[1] / "00_TB" / "PATTERN"


def load(path):
    px = []
    for line in path.read_text().split():
        v = int(line, 16)
        px += [(v >> s) & 0xFF for s in (24, 16, 8, 0)]
    return px


def one_seam(img):
    """img: list of rows. Returns seam columns (top to bottom)."""
    w = len(img[0])
    M = [0] * w
    back = [[0] * w]  # row 0 has no predecessor
    for i in range(1, H):
        r, u = img[i], img[i - 1]
        nM, nb = [0] * w, [0] * w
        for j in range(w):
            L, R, U = r[j - 1], r[(j + 1) % w], u[j]
            cu = abs(R - L)
            best, d = M[j] + cu, 0
            if j > 0:
                c = M[j - 1] + cu + abs(U - L)
                if c < best:
                    best, d = c, -1
            if j < w - 1:
                c = M[j + 1] + cu + abs(U - R)
                if c < best:
                    best, d = c, 1
            nM[j], nb[j] = best, d
        M = nM
        back.append(nb)
    j = M.index(min(M))
    seam = [0] * H
    for i in range(H - 1, -1, -1):
        seam[i] = j
        j += back[i][j]
    return seam


def carve(px, n):
    img = [px[i * W0:(i + 1) * W0] for i in range(H)]
    seams = []
    for _ in range(n):
        s = one_seam(img)
        seams.append(s)
        for i in range(H):
            del img[i][s[i]]
    return [p for row in img for p in row], seams


def main():
    ok = True
    for name, n in [("IMG00", 8), ("IMG00", 15), ("IMG00", 32),
                    ("IMG01", 11), ("IMG01", 25), ("IMG01", 32)]:
        out, seams = carve(load(PAT / f"{name}_in.dat"), n)
        gold = load(PAT / f"{name}_out_seam{n}.dat")
        cols = [int(l.split("(column ")[1].split(")")[0])
                for l in (PAT / f"{name}_seam{n}.dat").read_text().splitlines()]
        good = out == gold and cols == [c for s in seams for c in s]
        ok &= good
        print(f"{name} seam{n}: {'PASS' if good else 'FAIL'}")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
