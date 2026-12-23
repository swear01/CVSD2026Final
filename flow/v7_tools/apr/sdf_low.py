#!/usr/bin/env python3
"""sdf_low.py <SCE_pr.sdf> <period> [limit 0.895] [STA table: "<instance> <low>" per line]
Low pulse at the CLK pin of every SRAM as the simulation sees it: sum of the maximum rise / fall delays in the SDF from i_clk to each CLK pin.
A NOR2 / NAND2 with tied inputs has two arcs per edge. Verilog takes the smaller delay when both inputs switch together ("sim"); STA takes the larger; "worst" is
the least favourable mix (shortest rise, longest fall over every such cell). "fast" is worst with the minimum (fast view) delays, which the course simulation does not use.
Prints one line per SRAM, the largest difference to STA if a table is given, and PASS/FAIL: sim >= limit and worst >= 0.887; fast is information only."""
import re, sys
f, P = sys.argv[1], float(sys.argv[2]); lim = float(sys.argv[3]) if len(sys.argv) > 3 else 0.895
N = r"\(([^()]*)\)"
V = lambda t: (float(t.split(":")[0]), float(t.split(":")[-1]))   # (fast, slow)
wire = {}; cell = {}; typ = {}; inst = ""; rams = []
for l in open(f):
    s = l.strip()
    if s.startswith("(INTERCONNECT"):
        m = re.match(r"\(INTERCONNECT (\S+) (\S+)\s+" + N + r"(?:\s+" + N + ")?", s)
        if m: r = V(m[3]); wire[m[2]] = (m[1], r, V(m[4]) if m[4] else r)
    elif s.startswith("(CELLTYPE"): ct = s.split('"')[1]
    elif s.startswith("(INSTANCE"):
        inst = s[9:].strip().rstrip(")").strip(); typ[inst] = ct
        if ct.startswith("sram_1024x8"): rams.append(inst)
    elif "(IOPATH" in s and re.match(r"(CLK)?(INV|BUF)|NOR2|NAND2", typ.get(inst, "")):
        m = re.search(r"\(IOPATH (\S+) (\S+)\s+" + N + r"\s+" + N, s)
        if m: cell.setdefault(inst, {})[m[1]] = (V(m[3]), V(m[4]))
sta = {}
if len(sys.argv) > 4:
    for l in open(sys.argv[4]):
        c = l.split()
        if len(c) >= 2: sta[c[0]] = float(c[1])
def arrive(pin, k, mode, n=0):   # k 0 fast / 1 slow delays; (rise, fall, sense), each arrival measured from the edge at i_clk that causes it
    if n > 60: raise RuntimeError("loop at " + pin)
    if pin == "i_clk": return 0.0, 0.0, 1
    src, wr, wf = wire[pin]; wr, wf = wr[k], wf[k]
    if src == "i_clk": return wr, wf, 1
    i = src.rsplit("/", 1)[0]; arcs = cell[i]; ins = [p for p in arcs if i + "/" + p in wire]
    if not ins or len({wire[i + "/" + p][0] for p in ins}) != 1: raise RuntimeError("%s: %d clock inputs from different nets" % (i, len(ins)))
    buf = typ[i].startswith(("CLKBUF", "BUF")); R = []; F = []
    for p in ins:
        a, b, e = arrive(i + "/" + p, k, mode, n + 1); dr, df = arcs[p]
        R.append((a if buf else b) + dr[k]); F.append((b if buf else a) + df[k])
    return min(R) + wr, (max(F) if mode == "worst" else min(F)) + wf, e if buf else -e
bad = 0; lows = []; ws = []; fs = []; diff = []
for r in sorted(rams):
    try: a, b, e = arrive(r + "/CLK", 1, "sim"); a2, b2, _ = arrive(r + "/CLK", 1, "worst"); a3, b3, _ = arrive(r + "/CLK", 0, "worst")
    except (KeyError, RuntimeError) as x: print("FAIL %s: clock path not traced (%s)" % (r, x)); bad += 1; continue
    if e < 0: print("FAIL %s: inverted clock" % r); bad += 1; continue
    lo, w, q = P / 2 + a - b, P / 2 + a2 - b2, P / 2 + a3 - b3; lows.append((lo, r)); ws.append((w, r)); fs.append((q, r)); d = ""
    if r in sta: diff.append((lo - sta[r], r)); d = "  STA %.4f  SDF-STA %+.4f" % (sta[r], lo - sta[r])
    print("%-14s rise %.3f fall %.3f low sim %.3f worst %.3f fast %.3f%s" % (r, a, b, lo, w, q, d))
if diff: print("SDF minus STA: %+.4f .. %+.4f" % (min(diff)[0], max(diff)[0]))
z = [(0, "-")]; m1, m2, m3 = min(lows or z), min(ws or z), min(fs or z)
ok = not bad and lows and m1[0] >= lim - 1e-9 and m2[0] >= 0.887 - 1e-9
print("%s SRAM low pulse from the SDF at %.2f: %d SRAMs, smallest sim %.3f (%s, limit %.3f), worst %.3f (%s, limit 0.887); fast view, for information only: %.3f (%s)" % ("PASS" if ok else "FAIL", P, len(lows), *m1, lim, *m2, *m3))
sys.exit(0 if ok else 1)
