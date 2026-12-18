#!/usr/bin/env python3 -I
"""Regenerate the issue-#2 adversarial set (descriptions only; classmate's files unavailable).
usage: gen_cases.py OUTDIR      -> OUTDIR/<case>/{in.dat,gold.dat,meta}   (golden = tools/model/sce.py carve)"""
import sys, random, pathlib, multiprocessing as mp
REPO = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(REPO / "tools/model"))
import sce
sce.PAT = REPO / "00_TB" / "PATTERN"   # sce.py PAT path assumes the old model/ location
W, H = 188, 128

def rnd(seed): return random.Random(seed)
def blank(v=0): return [[v]*W for _ in range(H)]

def x01():   # 0x00/0xFF alternating pixels along each row (period 2), odd seam count 31
    return [[0xFF if x & 1 else 0x00 for x in range(W)] for y in range(H)]
def x02():   # 0x55/0xAA alternating pixels -> every bit flips between neighbours
    return [[0xAA if x & 1 else 0x55 for x in range(W)] for y in range(H)]
def x03():   # 1-pixel checkerboard
    return [[0xFF if (x + y) & 1 else 0x00 for x in range(W)] for y in range(H)]
def x04():   # 24-pixel (bank-aligned) column blocks toggling 00<->FF, block parity also flips per row
    return [[0xFF if ((x // 24) + y) & 1 else 0x00 for x in range(W)] for y in range(H)]
def x05():   # period-4 columns 00,00,FF,FF: |R-L|=255 on every column, identical rows -> straight seam cost 127*255
    return [[0xFF if (x >> 1) & 1 else 0x00 for x in range(W)] for y in range(H)]
def x06():   # noise + a flat low-energy corridor that jumps to a new place every 16 rows
    r = rnd(6); img = [[r.randrange(256) for _ in range(W)] for _ in range(H)]
    c = 94
    for b in range(8):
        c = r.choice([r.randrange(8, 60), r.randrange(120, 178)]) if b else c
        for y in range(16*b, 16*b+16):
            for x in range(c-2, c+3): img[y][x] = 0x80
    return img
def x07():   # noise + flat diagonal corridor: right across col 50 and 98, then back left (abrupt), abrupt value change at the crossings
    r = rnd(7); img = [[r.randrange(256) for _ in range(W)] for _ in range(H)]
    for y in range(H):
        c = 30 + y if y < 64 else 30 + 63 - (y - 64) * 2 // 1 % 100  # right to ~93 then left fast
        c = 30 + y if y < 80 else 30 + 79 - (y - 80) * 2
        c = max(2, min(W-3, c))
        for x in range(c-1, c+2): img[y][x] = 0x40 if y < 80 else 0xC0
        for x in (49, 50, 97, 98):
            if abs(x - c) > 3: img[y][x] = 0 if y & 1 else 0xFF
    return img
def x08():   # flat 0x80 + large pulses on columns 0,1,186,187 (cost-wrap neighbours) + s=29
    r = rnd(8); img = blank(0x80)
    for y in range(H):
        for x in (0, 1, 186, 187): img[y][x] = r.choice([0x00, 0xFF, r.randrange(256)])
    return img
def x09(): return blank(0)
def x10(): return blank(0xFF)
def x11():
    r = rnd(11); return [[r.choice([0, 0xFF]) for _ in range(W)] for _ in range(H)]
def x12():
    r = rnd(12); return [[r.randrange(256) for _ in range(W)] for _ in range(H)]

CASES = [  # name, generator, seams, stall%
    ("X01_tbout_00ff_s31", x01, 31, 0), ("X02_tbout_55aa_s17", x02, 17, 0), ("X03_checker1px_s32", x03, 32, 0),
    ("X04_bank24_toggle_s32", x04, 32, 0), ("X05_maxM_32385_s32", x05, 32, 0), ("X06_switch_corridor_s32", x06, 32, 0),
    ("X07_leftskip_killer_s32", x07, 32, 0), ("X08_cz_wrap_killer_s29", x08, 29, 0), ("X09_all_zero_s9", x09, 9, 0),
    ("X10_all_ff_s13", x10, 13, 0), ("X11_rand_00ff_s32", x11, 32, 0), ("X12_rand_full_s23", x12, 23, 0),
    ("X01_stall35", x01, 31, 35),
]
def words(px): return "\n".join("%02x%02x%02x%02x" % tuple(px[i:i+4]) for i in range(0, len(px), 4)) + "\n"

def first_seam_M(img):  # same DP as sce.one_seam, returns min M (for the X05 "maxM" check)
    w = W; M = [0]*w
    for i in range(1, H):
        r, u = img[i], img[i-1]; nM = [0]*w
        for j in range(w):
            L, R, U = r[j-1], r[(j+1) % w], u[j]; cu = abs(R-L); best = M[j] + cu
            if j > 0: best = min(best, M[j-1] + cu + abs(U-L))
            if j < w-1: best = min(best, M[j+1] + cu + abs(U-R))
            nM[j] = best
        M = nM
    return min(M)

def check_model():
    ok = True
    for name, n in [("IMG00",8),("IMG00",15),("IMG00",32),("IMG01",11),("IMG01",25),("IMG01",32)]:
        out, _ = sce.carve(sce.load(sce.PAT/f"{name}_in.dat"), n); g = sce.load(sce.PAT/f"{name}_out_seam{n}.dat")
        print("model vs official", name, n, "PASS" if out == g else "FAIL"); ok &= out == g
    return ok

def build(args):
    out, name, gen, n, stall = args
    d = out / name; d.mkdir(parents=True, exist_ok=True)
    img = gen(); px = [p for row in img for p in row]
    gold, _ = sce.carve(px, n)
    (d/"in.dat").write_text(words(px)); (d/"gold.dat").write_text(words(gold))
    extra = f" firstseamM={first_seam_M(img)}" if "maxM" in name else ""
    (d/"meta").write_text(f"seam={n} stall={stall}{extra}\n")
    return name, n, stall, extra

def sweep(args):   # IMG00 real image, golden by model, SEAM_NUM 8..32
    out, n = args
    d = out / f"SW_IMG00_s{n}"; d.mkdir(parents=True, exist_ok=True)
    px = sce.load(sce.PAT / "IMG00_in.dat"); gold, _ = sce.carve(px, n)
    (d/"in.dat").write_text(words(px)); (d/"gold.dat").write_text(words(gold)); (d/"meta").write_text(f"seam={n} stall=0\n")
    return d.name, n, 0, ""

if __name__ == "__main__":
    out = pathlib.Path(sys.argv[1]); out.mkdir(parents=True, exist_ok=True)
    if "--check" in sys.argv: sys.exit(0 if check_model() else 1)
    with mp.Pool(12) as p:
        for r in p.imap_unordered(build, [(out, *c[0:1], c[1], c[2], c[3]) for c in CASES]): print(r, flush=True)
        for r in p.imap_unordered(sweep, [(out, n) for n in range(8, 33)]): print(r, flush=True)
