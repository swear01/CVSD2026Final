> Historical paths (`exp/...`, `legacy_v7/`, `~/.local/state/r1540x/...`) no longer exist in this tree; see tag `archive/pre-cleanup-1218:<old path>`. Moved docs are referenced by their new paths.

# BOUND_1540 — lower bound for period 1.540 by wall family (W2o, 2026-12-13, first pass)

Question (from the user via MAIN): can 1.540 be proven impossible, using only lib numbers and the fixed Q25 floorplan?

**Answer: (b).** No family is below 0 in the optimistic ideal, so there is no infeasibility proof. One family is negative at zero clock skew: the SRAM read, forced by the lib. The fixed floorplan and the SRAM input headroom pay for it (worst +0.052). Draw-vs-ideal gaps are 0.24–0.65 ns per family, and almost all of it is cell delay under real load (placement spread, fanout, sizing). Skew and wire RC are about 0. Caveat: an ideal ≥ 0 means *not provably infeasible*. It does **not** mean feasible (see §5).

Scripts and data: `~/.local/state/r1540x/w2-exec/bound/`. Inputs:
- `libp.py` (NLDM parser);
- `ista.py` (ideal STA over the dkqa netlist);
- `fam.py` and `chain.py` (family table and SRAM chain);
- `geo.py` (fixed-floorplan radius);
- `icg.py` (C9);
- `ideal2.py` (per-path gap split).

Reference draw is dkqa. Draw values are its G2 endpoint setup slack at exact 1.540 with uncertainty 0 (`extracted_G2_setup.tsv`).

## 1. Library and geometry constants (no draw numbers)

All timing is from the slow corner: `CBDK_IC_Contest_v2.5/SynopsysDC/lib/slow.lib` and `sram_1024x8_t13_slow_syn.lib`.

| item | value |
|---|---|
| fastest c2q, Q-only flop | DFFHQX4 [lib value] ns (CK slew [lib value], [lib value] fF); DFFHQX8 [lib value] |
| c2q, QN-using flop | DFFX4 QN [lib value]; DFFTRX4 Q [lib value] / QN [lib value] |
| setup (D [lib value] / CK [lib value]) | DFFHQX8 [lib value], DFFHQX4 [lib value]; DFFX4 [lib value]; EDFFHQ D [lib value] / E [lib value] |
| ICG | TLATNCAX8 CK→ECK [lib value] ([lib value] fF) / [lib value] ([lib value] fF); E setup [lib value] |
| gate FO4, best size | INV [lib value], NAND2 [lib value], NOR2 [lib value], AOI22 [lib value], XNOR2 [lib value], CLKINV [lib value] |
| buffered wire | ≈[lib value] ns/mm (INVX20 every 1.3–1.5 mm; M3 [lib value] Ω/µm, [lib value] fF/µm) |
| SRAM CLK→Q | [lib value] fall / [lib value] rise at 0 load, CLK slew [lib value]; ≈[lib value] at 6 fF |
| SRAM setup | A [lib value], D [lib value], WEN [lib value] (CEN [lib value], but CEN is tied low, so not applicable) |
| SRAM clock limits | min_period [lib value]; pulse low ≥ [lib value], high ≥ [lib value] |

Floorplan facts:
- Die is 2016 × 1339 µm, with 28 SRAMs in 7 columns × 4 rows.
- Standard cells sit in **two channels**, each 2016 × 185 µm: y 242–427 and y 911–1097.
- Every SRAM pin faces a channel, about 17.5 µm in from the macro edge.
- Q[0..7] pins sit at x + 32…255 within each macro.

## 2. Lib-only facts that bind at 1.540

1. **SRAM read (C5/C14): ideal at zero skew is below 0.**
   - Best case is CLK→Q [lib value] + best setup ≈ [lib value] = **[lib value] > 1.540**.
   - So any SRAM-Q capture needs at least **+44 ps** of useful skew (SRAM CLK earlier than the capture flop).
   - With the current capture structure (INV+NOR2 read_issued gating, DFFX masters), the ideal need is **+0.08 to +0.25**. By bank: 20–23 −0.082; 0–11 −0.15; 12–15 −0.17; 16–19 −0.245.
2. **C5 Q-arc rule (≤ 1.530):** the intrinsic value is [lib value] plus load, so about +40 ps of headroom. It is not a wall. dkqa Q arc is [lib value]–[lib value].
3. **C4 duty:** at 1.540, high time must be ≤ 0.653, so the leaf INV duty distortion must be ≥ 0.117 ns. This is feasible and already in place.
4. **min_period [lib value] ≤ 1.540:** holds, with only +4 ps of margin. **1.520 is lib-illegal for the SRAM.** The next legal step under A54 is 1.540, so 1.540 is the last period the SRAM allows.

## 3. Family table (ideal vs best draw dkqa)

Column definitions:
- **B0**: the hard optimistic bound. Best master and size per stage, logical fanout at minimum sink caps plus 1 fF per sink, buffers collapsed, ideal FO4 buffer tree when load > 50 fF, zero skew, unate-aware.
- **B1d**: B0 with X2 sink caps plus 2 fF per sink, and flop duplication allowed (no tree on flop outputs). This is a "realistic sizing" reference, not a bound.
- **gap**: B1d at the worst draw endpoint minus the draw slack.

| family | nEP | draw G2 worst | B0 min | B1d min | gap @ worst | gap split (dkqa paths) |
|---|---|---|---|---|---|---|
| SRAM read (Q→capture, C5/C14) | 223 | −0.052 | **−0.241** | **−0.245** | −0.095 | draw uses +0.10–0.13 skew; covered by §4 chain |
| SRAM-in A (PTR A[8]/C10) | 280 | −0.015 | +0.334 | +0.534 | +0.549 | PA8 dont_touch flop at macro |
| SRAM-in D (cwr→G_IMG D, C10/C6) | 224 | −0.033 | +0.517 | +0.509 | +0.542 | — |
| SRAM-in WEN | 28 | +0.020 | +0.823 | +0.809 | +0.809 | — |
| C9 ICG-E (incl. CCOpt insertion) | 73 | −0.003 | ra +0.055, qarow +0.254 (4070 sinks, 5 levels) | — | ≈ +0.25 | E launch and ICG tap placement |
| s1 sL/sR/sU | 1077 | −0.053 | +0.378 | +0.197 | +0.547 | skew +0.04, wire RC 0, cell +0.57 |
| winbase/bs2 | 216 | −0.051 | +0.287 | +0.050 | +0.548 | skew +0.02, cell +0.59 (HPWL 200–480 µm, 11 nets) |
| G3/u3 (G3TQ/u3_tq/st) | 48 | −0.040 | +0.265 | +0.063 | +0.394 | — |
| qdl | 192 | −0.027 | +0.449 | +0.234 | +0.508 | — |
| qcu | 191 | −0.039 | +0.436 | +0.158 | +0.422 | cell +0.54 |
| qdr/qrs | 215 | −0.048 | +0.466 | +0.285 | +0.478 | cell +0.60 |
| plq/cz | 16 | −0.036 | +0.433 | +0.337 | +0.387 | — |
| hs | 42 | +0.023 | +0.391 | +0.118 | +0.341 | — |
| yc/f4/f6/w4/c0l | 263 | −0.041 | +0.287 | +0.192 | +0.382 | cell +0.50–0.62 |
| orec/tovr | 96 | −0.029 | **+0.179** | **+0.030** | +0.059 | thinnest r2r ideal (so→orec, 10 stages) |
| w4cx (cwx→) | 208 | −0.024 | +0.238 | +0.057 | +0.434 | w4cx25 ideal is fixed-floorplan bound (§4) |
| SRAMQ_L 2nd stage (cS/cX/cB) | 76 | +0.006 | +0.243 | +0.090 | +0.244 | HPWL 800–960 µm vs forced radius 147 µm |
| ltr/early | 41 | −0.041 | +0.309 | +0.236 | +0.397 | — |
| u365 out / G365B | 163 | −0.009 | +0.035 | (−0.18 artefact) | — | B1d tree penalty > real; draw +0.075 |

Notes:
- B1d can come out *below* the draw (W1OR: B1d −0.18, draw +0.075). That means B1d's 0.10 per level tree penalty is pessimistic, so only B0 is a bound.
- The B0/B1d stage sizing is internally optimistic: upstream sees X2 or minimum cap, downstream picks the best size. Gaps are therefore upper estimates of the recoverable amount.

## 4. SRAM chain with fixed geometry

Why chains: the SRAM read is negative at zero skew, so it has to borrow time. It can only take it from the SRAM input side, since the SRAM CLK is early. The chain is SRAM-in → SRAM → from_read → next stage. The wire is forced by the L1 1-center radius over the Q-pin boxes of the banks feeding each endpoint, at 0.135 ns/mm.

| chain endpoint | banks | forced radius | ideal chain3 (B1d) | draw |
|---|---|---|---|---|
| g_dpx_w4cxe w4cx25 | 0,1,12,13 (opposite corners) | 1057 µm (0.143 ns) | **+0.052** (tightest) | −0.008 |
| sqr_reg (fan-in 6 banks) | e.g. 7–13 + 23 | 612–1057 µm | +0.178 | +0.018 |
| g_dp w4cx | — | 1057 µm | +0.214 | — |
| cwr | — | 1057 µm | +0.273 | — |
| plq | — | 1057 µm | +0.333 | — |
| cS/cX/cB/R (banks 20–23) | 20–23 | 147 µm | +0.517…+0.64 | ≈ +0.01…+0.05 |

All chains are ≥ 0, so there is no geometric infeasibility. The tightest is w4cx25 (+52 ps): edge lanes gather banks from opposite die corners.

## 5. Conclusion and targets

**(b) All ideal slacks ≥ 0 once lib-forced skew is allowed.** 1.540 is not provably infeasible from lib + Q25 geometry.

What this leaves open:
- The proof does not show feasibility.
- Every r2r family sits 0.3–0.6 ns below its optimistic ideal.
- The thinnest ideals, where real loss will bind first, are:
  - orec/tovr: B0 +0.179 / B1d +0.030;
  - u365 out: B0 +0.035;
  - SRAM read: needs +0.08–0.25 skew from SRAM-in;
  - w4cx25 chain: +0.052.

Biggest gaps, as targets for the next physical/RTL change:

1. **SRAMQ_L / cS-cX-cB gather.** Launch→capture is 600–790 µm against a forced radius of 147 µm, so placement loses about 0.5 mm, roughly 0.07 ns of wire plus load-driven cell delay. Fix: place cS/cX/cB/R_* (banks 20–23 consumers) in the top-left channel next to banks 20–23 using a soft region or guide. No RTL change.
2. **w4cx25 edge lanes** (forced 1.06 mm, ideal +0.052). **Remove with W2_CXGE** (cwx[0]=cwr[0], cwx[25]=cwr[25]); already gate-clean on union3, reclaim −4.85k. Alternative is a floorplan bank permutation so lanes 0/25 read adjacent banks.
3. **SRAM read skew budget.** The lib forces ≥ +44 ps. The capture-side INV+NOR2 gating and DFFX masters raise that to +0.08–0.25. Options:
   - Capture raw Q into a Q-only DFFHQX8 placed at the pin, then apply the read_issued gating one stage later. This costs about 0.10 of skew and one cycle-exact RTL change on the from_read path. It must keep internal decisions identical.
   - Or keep SRAM CLK leaf early by ≥ 0.25 (current practice).
4. **r2r cell gap 0.4–0.6** (s1, winbase, qdr, qcu, yc, sqr). Skew and wire RC are about 0, so the loss is load and sizing at util ~0.66.
   - Per-family HPWL is 200–480 µm on 11-net paths, which is 2–5× the pin load.
   - Levers: placement locality (cluster each lane's g_dp cone in its channel next to its bank), flop duplication on high-fanout launches (fv, r370_xrq, so), and DNH-type DFFTR removal.
5. **orec/tovr** has the thinnest ideal of the r2r families (B1d +0.03). It is the one family where RTL depth (10 stages from so_reg) is the bound. **DNH** (dn/nR DFFTR → DFFHQX4, reclaim −6.25k) attacks it. Its remaining X3 noise needs a re-synth.

## 6. Method limits

- The logic graph is taken from the post-route dkqa netlist, so it includes innovus restructuring and FE_OFC inverter pairs. That makes it slightly pessimistic.
- Edges are unate-aware, but there is a single slew of 0.08 per stage and no SI.
- Loops are not solved globally. Skew is credited only along the SRAM chain (§4) and for the ICG insertion (C9).
- r2r families use zero skew, which is conservative for the bound.
