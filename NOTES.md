# Final Project: Seam Carving Engine (SCE)

Due 2026-12-22 13:59:59 (UTC+8), no late submission. Presentation 12-29 (top teams, bonus).
Spec: `materials/115-1_final.pdf`; starter unpacked in place (`00_TB` … `05_POST`, SRAMs, `reports/design.spec`).

## Task
Input 188×128 8-bit image, 4 px/word raster order (MSB byte = leftmost pixel), `i_seam_num` 8–32.
Remove `i_seam_num` vertical seams one at a time with forward energy, then stream the
(188-n)×128 image out, 4 px/word. Valid/ready input, valid-only output.

Per seam: costs with wrapped neighbours (U = p[i-1][j], L = p[i][j-1], R = p[i][j+1], wrap at the row ends):
CU = |R-L|, CL = CU+|U-L|, CR = CU+|U-R|; row 0 costs and M are 0.
M[i][j] = min(M[i-1][j]+CU, M[i-1][j-1]+CL, M[i-1][j+1]+CR), tie priority U, L, R;
column 0 drops L, column w-1 drops R. Backtrace from the leftmost minimum of the bottom row.

## Rules that matter
- At least one SRAM macro (`sram_1024x8_t13` 69,557 um², `sram_8192x8_t13` 280,773 um²).
- Grade: baseline 50 (RTL 10, gate 10, APR 30) + performance 40 (die area × total sim time of the
  32-seam patterns PAT2, PAT5, hidden PAT7) + report 10. Any DRC/LVS error or failing post-layout
  sim (hidden PAT6/7 included) zeroes performance.
- Area = **die area** (TA reply 11-18 on COOL [Final Project] Discussion Question 1, entry 978057; p.27 "core area" was a slide error). Hand-ICG question posted as Question 2 (entry 978913, 11-21); TA allowed hand-instantiated ICG cells (979385, 11-21) as long as gate-level and post-layout sims pass. Question 3 (entry 981038, 11-24) asks whether the SDC I/O delays and set_load must stay fixed and whether an internal divided clock (core at 2×CYCLE, I/O at CYCLE) is allowed, with I/O delay scaling by CYCLE (the −11 % I/O clock split lever); no answer yet.
- Max 2,500,000 cycles per pattern. APR: 2 um VDD/VSS ring, ≥1 vertical stripe set, follow pins, core filler, GDS.

## Golden model
`model/sce.py` reproduces all six public outputs and every seam column in `*_seamN.dat`
(`python3 final/model/sce.py`).

## First measurements
- Image = 24,064 B: 3× 8192x8 (842k um², 3 B/cycle) or 24× 1024x8 (1.67M um², 24 B/cycle).
- M fits 16 bits (≤127×510). One M row = 188×16 b.
- After a seam is removed, only ~10–13% of the M matrix changes (per-row changed span: IMG00 avg 13.6%
  / max 24%, IMG01 avg 10.2% / max 22%). Incremental recompute could cut seams 2–32 by ~7×, but needs
  the whole M (≈48 KB) kept in SRAM.

## Architecture v1 (chosen 11-17)
Facts: 1024x8 Q delay 1.5 ns, min period 1.54 ns, LEF 271.5×225.9 um; 8192x8 Q 2.1 ns, 2.18 ns,
462.5×607.1 um. Score area is the die area, so macro count drives A.

- Image: 24× 1024x8, column j -> bank j%24, address row*8 + j/24 (128 rows × 8 = 1024, exact fit).
  One address reads 24 px of a row, so a full row is 8 cycles.
- Back pointers: 6× 1024x8, 2 b per cell, 24 cells = 6 B written per cycle beside the image read
  (also an exact 1024 fit). Image and pointer banks never conflict.
- DP: 24 cells/cycle, prev-row pixels and prev-row M (16 b) in flops (~4.5k), current row
  double-buffered so wrap neighbours are available; 2 pipeline stages, target ~3 ns.
- Seam removal: the seam column per row (128 B flops) from the backtrace; the next DP pass shifts
  the row in the stream and writes back only the chunks after the seam (avg ~4 of 8).
  The last seam is skipped on the output stream instead of written back.
- Seam 1 DP overlaps the input (input-bound, 6016 cycles).

Estimate: per seam 128 × (8 read + ~4 write) + ~200 backtrace ≈ 1.7k cycles;
total ≈ 6.0k in + 31 × 1.7k + 5.0k out ≈ 65k cycles. Area ≈ 30 × 69.6k = 2.09M SRAM + ~0.3M logic.

Rejected: 3+1× 8192x8 (3 B/cycle, ~390k cycles at a slower clock: ~4× worse A×T);
48 banks (half the cycles, double the SRAM: same A×T, I/O floor of 11k cycles dominates);
incremental M (needs ~385 Kb of M in SRAM, at least doubles area for ~2.5× time).

v2 ideas once v1 passes gate sim: base-3 pointer packing (5 trits/byte -> 5 pointer banks, -1 macro);
lazy compaction (write back every other seam, 3:1 shift on read); compact bottom rows during the
backtrace while the image banks are idle; clock period sweep.

## RTL v1 status (11-18)
`01_RTL/SCE.v` passes all six public patterns in VCS RTL sim (`final/tools/fsim.sh`, runs on host3):
PAT0 23,197 · PAT1 33,463 · PAT2 60,830 · PAT3 30,974 · PAT4 55,960 · PAT5 67,285 cycles.
- The testbench changes `i_in_data` on the clock edge, so the input is registered once before the SRAM write;
  driving the SRAM straight from the ports wrote every word one lane group late.
- Seam 1 does not overlap the input yet (a full DP pass after the input), and the 8-cycle argmin runs after the pass.
- Buffers in flops: nb / cur / prv rows (3 × 192 B), M (192 × 16 b), seam shift register (128 B): ~9.7k flops, not yet synthesized.
- `+define+SCE_DBG` prints every seam column (compare with `*_seamN.dat`).

## Cycle reductions (branch cld/sce-cycles-70d456, 11-18)
Cycles per pattern, VCS RTL sim (`tools/fsim.sh`), all six PASS after every step. Score input: PAT2 + PAT5.

| step | PAT0 | PAT1 | PAT2 | PAT3 | PAT4 | PAT5 | PAT2+PAT5 |
|---|---|---|---|---|---|---|---|
| v1 baseline | 23197 | 33463 | 60830 | 30974 | 55960 | 67285 | 128115 |
| + slot forwarding (nb -> cur, no +2 bubble) | 22173 | 31674 | 58815 | 30723 | 55561 | 66796 | 125611 |
| + seam-1 DP built from the input stream | 21021 | 30522 | 57663 | 29571 | 54409 | 65644 | 123307 |
| + lazy compaction NL=2 | 21021 | 30520 | 54762 | 27771 | 49827 | 59523 | 114285 |
| + lazy compaction NL=3 (kept) | 21021 | 29885 | 53370 | 26860 | 47967 | 57028 | 110398 |
| + lazy compaction NL=4 | 21021 | 29885 | 52222 | 26162 | 46631 | 55311 | 107533 |

Total vs v1: -13.8% (NL=3), -16.1% (NL=4) on PAT2+PAT5.

- **Slot forwarding** (idea 2): the last chunk read is merged into `cur` straight from `nb_n`, so a slot is max(R+1, R+W, nC+1) cycles. +0 flops.
- **Input overlap** (idea 1): rows 2.. start their DP as soon as the row is complete (`S_IN`/`S_TAIL`, `isw`); the seam-1 pass disappears (-1152 cycles on every pattern). +1 flop (`isw`).
- **Lazy compaction** (idea 3): a seam is no longer written back right away. Per row, `T[row]` holds up to NL sorted thresholds t_i; the read path produces out[O] = stored[O + #{t_i <= O}] (NL-way lane shift, with the last NL lanes of the previous chunk patched from the next chunk). A new seam column d is inserted pipelined during the backtrace (keep t <= d, insert d, decrement t > d). A write pass happens every NL-th seam; the output pass drops all pending seams on the fly. Flops: `T` = NL x 1024 replaces the old 1024-flop `sr`, so +1024 (NL=2), +2048 (NL=3), +3072 (NL=4) vs v1, plus `pend`/`pins` (3 b each), `wrp`, `btd`.
  NL=2 -> 3 buys -3.4% for 1024 flops, NL=3 -> 4 only -2.6%, so NL=3 is kept (`localparam NL`). Re-check against synthesized area; NL=2 is the fallback if the flop/mux cost is higher than ~3%.
- Rejected: argmin on the fly (idea 4, ~0.4%, adds a 24-input compare per bottom-row chunk); overlapping the output pass with the last backtrace (output row 0 needs the last seam's row-0 column, which the backtrace produces last); per-row offset storage (needs a barrel shifter); 2 rows/cycle backtrace (multi-bank pointer addressing).
- Timing risk: the read path now has an NL-input threshold compare + (NL+1):1 lane mux in front of `nb_n`/`cur`, and `T` has a 3-way (shift right / rotate left / hold) per-bit mux; not synthesized yet.

## Area reductions (branch cld/sce-area-672198, 11-18)
Quick DC compile (`tools/asyn.sh`, 10 ns, um^2), on top of final-sce d339810. Cycles identical to d339810 after every step (PAT0 21021, PAT1 29885, PAT2 53370, PAT3 26860, PAT4 47967, PAT5 57028, all PASS in VCS).

| step | SRAM | flops | comb | total | vs d339810 |
|---|---|---|---|---|---|
| d339810 (NL=3) | 2,086,719 | 298,853 | 512,915 | 2,898,487 | - |
| + (a) base-3 pointer packing (5 pointer banks, 29 macros) | 2,017,162 | 298,551 | 514,482 | 2,830,194 | -2.4% |
| + (c) drop `cur` (kept) | 2,017,162 | 260,269 | 511,118 | 2,788,548 | -3.8% |

Critical path (arrival at 10 ns target): 10.24 ns before, 10.11 ns after. No timing regression, but also no headroom: the minimum period is about 10 ns, not 5.

- **(a) base-3 packing**: 3 trits per 5 bits, 8 groups per 40 bits, so a 24-cell write is 5 bytes and the pointer store drops from 6 to 5 banks (-1 macro, -69.6k). Encode/decode logic is about +1.6k comb, flops flat.
- **(c) drop `cur`**: `nb` is the only current-row buffer; `prv` takes the old `nb` chunk t at the end of DP cycle t. `hd[0:3]` holds the first 4 bytes of the row being computed (also the wrap pixel for R), `pl_n/pl_c` hold the last pixel (captured at landing, patched from `fixq` when the last lane is in a lazy-compaction fix chunk). The last slot writes back from `nb`; the output stage uses `prv` as its shift register. -192 flops x 8 = -38.6k flops, -3.4k comb measured.
- Rejected / not applicable:
  - (b) cheaper seam register (2-bit steps): `T` replaces `sr` in the lazy-compaction design, nothing left to shrink.
  - M saturation or relative storage: unsafe for the hidden pattern, M reaches 127 x 510.
  - M in SRAM: 48 bit-lanes per cycle, no macro fits.
  - T in SRAM: backtrace needs ~12k extra cycles (about +22% time) for -6.6% area.
  - Dropping `prv`: needs SRAM re-reads, costs cycles.
  - Rotating chunk windows instead of the 8:1 muxes (`cw`, `pw`, `mw`, `wdat`): estimated 100-150k um^2 but not implemented.
- Risk: (c) has a different last-chunk/last-pixel path; verified on all six public patterns, input-phase and last-slot cases are covered by PAT0..5 seam counts 8..32. Worth re-running after any change to `NL` or the input-phase logic.

## Synthesis + timing (branch cld/sce-syn-de1b57, 11-18)
On top of final-sce ca32bf3 (base-3 packing, no `cur`). Flow: `CYCLE=<ns> TAG=x tools/syn.sh` (DC on host3, `02_SYN/syn.tcl`, 29 SRAM macros black boxes, slow corner, wire load `tsmc13_wl10`, clock latency 0.5 / uncertainty 0.1 / IO delay 1); reports land in `02_SYN/out_<TAG>/Report` (area, max/min timing, `SCE_syn.endpoints` = all endpoint slacks). `tools/fsim.sh` = six-pattern RTL sim, `tools/asyn.sh` = quick area-only compile. A compile takes 25-60 min. Since 11-23 `syn.sh` runs DC on 8 cores (`CORES=8` default, same netlist as 1 core: HEAD at 1.80 gave 2,749,946.63 both ways, 7.6 vs 14.5 min). `FAST=1` stops after the second `optimize_netlist` and drops runs whose first compile misses by >0.20 ns; over 235 past host3 runs that ended timing-clean, its area was within 0.04% of the full flow (p90, max 0.10%). Use FAST for ranking only: the skipped passes fix hold. `tools/synbatch.sh TAG:CYCLE[:RTL] ...` launches one syn.sh per variant at once on the least-loaded of host4 / host3 / host1 (8 cores per job) and prints area / WNS / violations; `RTL=` on syn.sh and fsim.sh swaps in a variant SCE.v without touching the repo.

**Critical path.** The ca32bf3 DP was ~10 ns (SRAM Q 1.5 ns + 3-op 24-lane min + pointer pack + M write). Pipelined to reach 4 ns:
- argmin: 3-stage tree (`t1/t2/t3`, valid chain `v1..v3`, S_DRN state), +96 cycles on PAT2/PAT5;
- DP split in two stages: stage 1 sums (`sU_r/sL_r/sR_r`, `s2v/s2k/s2row`), stage 2 compare + pointer pack + M write.
Remaining 4.0 ns endpoints at slack 0.00: `s1cl/s1cr` (stage 1 sums), `pd` (pointer pack), `M`. Hold min slack +0.07.

| period | total area (um^2) | SRAM / flops / comb | slack | est. area x (PAT2+PAT5 cycles) x T |
|---|---|---|---|---|
| 4.0 (chosen) | 3,103,231 | 2,017,162 / 335,447 / 750,623 | 0.00 MET | 1.373e12 |
| 3.9 | 3,138,060 | 2,017,162 / 338,232 / 782,666 | -0.02 | 1.353e12 (not met) |
| 3.8 | 3,150,005 | | -0.10 | not met |
| 3.5 | 3,190,141 | | -0.27 | not met |

(3.5-3.9 are from the RTL before the padding fix below; 4.0 is re-run on the final RTL. 11,666 sequential cells at 4.0.) Cycles (RTL, VCS, all PASS): PAT0 21,045; PAT1 29,930; PAT2 53,466; PAT3 26,893; PAT4 48,042; PAT5 57,124; PAT2+PAT5 = 110,590. A 3.9 compile that meets 0 would be ~1.9% better but needs its own gate sim; not pursued.

**Gate sim (PAT2, 4.0 ns, `03_GATE`, SDF annotated): PASS, 53,467 cycles, 213,868 ns.**
Setup: testbench `PERIOD` = synthesis period, SRAM model uncommented in `gate_sim.f`, `+fsdbon` removed, `-v .../tsmc13_neg.v`.

**X-pessimism bug found by the gate sim.** Image width 188 = 7x24 + 20, so lanes 20-23 of chunk 7 (columns 188-191) are never written and read as X from SRAM. RTL `if (X)` takes the else branch and hides it; the netlist propagates it: X costs -> X `dir_n` in those lanes -> the base-3 pointer group (3 lanes share 5 bits) holding a real lane becomes X -> `trit()` X in the backtrace -> `bcol`/`tnew` X -> `T` X -> `nb` X, hang. Fix (one line, stage 2b): `if (s2k == lastk && g2 > lastl) dir_n[g2] = 2'd0;`. No cycle change, area +0. Any new pipeline or packing that mixes lanes must keep masking lanes past `lastl`.

## Clock sweep below 4.0 ns (branch final-clk)
Same RTL family (6-bank 2-bit pointers, padding-lane mask kept). "old RTL" = before the p/bi async reset below. A x T uses PAT2+PAT5 cycles (110,782 on the current RTL; old-RTL rows use 110,590).

| period | RTL | area (um^2) | setup | hold | A x T | note |
|---|---|---|---|---|---|---|
| 3.5 | old | 3,048,649 | MET 0.00 | +0.20 | 1.180e12 | |
| 3.2 | old | 3,202,744 | MET 0.00 | +0.20 | 1.133e12 | gate sim hangs (X, see below) |
| 3.1 | old | 3,264,419 | MET 0.00 | +0.20 | 1.119e12 | gate sim hangs |
| 3.0 | old | 3,075,891 | -0.60 | +0.07 | not met | |
| 2.8 | old | 3,095,878 | -0.86 | +0.07 | not met | |
| 3.2 | async p/bi | 3,200,559 | MET 0.00 | +0.17 | 1.134e12 | |
| 3.1 | async p/bi only (pre-dn fix) | 3,194,114 | MET 0.00 | +0.19 | 1.097e12 | gate sim hangs (dn X); superseded, not reproducible with the dn-fixed RTL |
| 3.1 | async p/bi/dn (d4926f4) | 3,226,110 | -0.03 | +0.19 | not met at 3.1 | DC variance vs the row above; reported at 3.15 below |
| 3.1 + `sync_set_reset` directive | async p/bi/dn | 3,276,808 | -0.04 | +0.20 | not met | dropped: area +1.6%, no timing gain |
| **3.15 (chosen)** | async p/bi/dn, netlist synthesized at 3.1 | 3,226,110 | **MET +0.02** | +0.19 | **1.126e12** | PAT2 + PAT5 gate sims PASS at testbench PERIOD 3.15 with the SDF as-is |
| 3.15 re-synth | async p/bi/dn | 3,245,180 | MET 0.00 | +0.19 | 1.132e12 | worse than the 3.1-netlist-at-3.15 row; not gate-simmed |
| 3.2 re-synth | async p/bi/dn | 3,211,727 | MET 0.00 | +0.19 | 1.139e12 | worse; not gate-simmed |
| 5-bank base-3 pointers, 3.2 | old | 3,068,271 | -0.39 | | not met | parked; would also need the p/bi fix |

**Second X-pessimism bug (gate sim ran out of cycles at 3.2 ns).** With the 3.2 netlist, PAT2/PAT5 reset fine but `st` went X near cycle 27k and the testbench hit 2.5M cycles. Root cause: DC implemented the synchronous reset of `p[4]` and `bi[5]` as `x ^ x` inside the incrementer. RTL treats that as 0; the 3-valued gate sim keeps it X, it reaches the backtrace/`st` control and everything after is X. Same mechanism hit `dn` (argmin drain counter, never reset: `dn <= 0` came out as `0x0`, so `dn == 5` was X at the first S_DRN, cycle 6045, and st/bi/bfirst went X; found by a first-X probe on the SDF netlist; it hung at PERIOD 4.0 too, so not timing). The 3.1 gate sim with p/bi fixed only still hung for this reason. Fix: `p`, `bi` and `dn` get their own `always @(posedge i_clk or posedge i_rst)` block (16 flops, area change in the noise). Cycles unchanged (PAT2 53,562, PAT5 57,220, all six RTL sims PASS). Rule of thumb: control counters that feed state decisions should use an async reset so the netlist has a real clear on every bit.

**Reported period 3.15 for a 3.1-synthesized netlist.** The 3.1 synthesis missed setup by 0.03 ns (DC run-to-run variance; an earlier near-identical RTL met 0.00 at 3.1). The same netlist (`SCE_syn.ddc/.v/.sdf` from the 3.1 run) re-timed at CYCLE 3.15 gives setup MET +0.02, hold MET +0.19. PAT2 and PAT5 gate sims (VCS, SDF back-annotated, testbench PERIOD 3.15) both PASS. First-X probe on the same netlist: the only X registers are `bc bl bcol pd pl_n pl_c msave` at cycle 41 in idle state (before the first image data), and `st` never goes X. The `sync_set_reset` directive was tried and dropped (worse area, no slack gain).

Cycles are +192 vs the 4.0 baseline (110,782 vs 110,590) because this RTL has the deeper argmin/split-cost pipeline (about +96 cycles per 32-seam pattern); the period gain (4.0 -> 3.15) outweighs it. A x T 1.126e12 vs 1.373e12 at 4.0 (-18%).

Risks: PAT2 and PAT5 gated, hidden PAT7 not (other widths/seam counts, same padding logic); slack at 3.15 is only +0.02, so any RTL edit needs a re-synthesis and re-gate-sim at the same period; DC variance means re-synthesizing the same RTL may land at a different slack.

## final-lim: clock sweep after pin flops + DP pipeline cuts (branch final-lim)
Cycles (RTL, VCS, six patterns PASS): step 3b / 4a / 4b-1 all PAT0 21,357 · PAT1 30,547 · PAT2 54,238 · PAT3 26,998 · PAT4 48,279 · PAT5 57,416 (PAT2+PAT5 = 111,654; baseline final-clk 110,782).

| step | period | area (um^2) | setup | hold | note |
|---|---|---|---|---|---|
| 3b | 2.6 / 2.4 / 2.2 | 3,151,761 / 3,165,880 / 3,168,864 | -2.11 / -2.11 / -2.29 | +0.07 | slot-control path |
| 4a (registered slot constants) | 2.6 / 2.4 / 2.2 | 3,344,139 / 3,303,169 / 3,332,235 | -0.17 / -0.45 / -0.65 | +0.07 | DP M mux+add |
| 4b-1 (DP split: M mux, cost sums, best+M write) | 2.6 | 3,173,610 | MET 0.00 | +0.07 | A x T 9.21e11 |
| 4b-1 | **2.4** | 3,291,617 | MET 0.00 | +0.07 | A x T 8.82e11; **gate sim PAT2 54,239 + PAT5 57,417 PASS (SDF annotated, PERIOD 2.4, tools/gsim.sh)** |
| 4b-1 | 2.2 | 3,390,655 | -0.18 | +0.07 | worst: t_reg -> wk decode -> wdat mux -> idat; ~55 endpoint families within 0.05 |
| 4b-1 | 2.3 | 3,386,622 | -0.02 | +0.07 | not met |
| 4b-1 | 2.0 | 3,378,101 | -0.37 | +0.07 | not met |
| 4b-1 | 1.8 | | -0.55 | +0.07 | not met |

## final-x: gate-sim X fix (branch final-x, from final-ctl2)
- Gate sim at 2.0 ns printed tens of thousands of "Timing violation" lines (no-reset flops carrying X). Source: the image SRAM row is 188 px = 7x24 + 20, so chunk 7 lanes 20..23 are never written and read X; that X circulates iqr -> cq -> nb -> wdat -> idat -> SRAM.
- Fix: `iqr` zeroes lanes 20..23 when the chunk read is 7 (`k7p2`, one flop + 32 ANDs). No resets added.
- Result (2.0 ns, gp.sdc): WNS 0.00 over all groups, hold +0.56, area 3,242,238 (ctl2 3,244,020), RTL cycles unchanged (PAT2 54,419 / PAT5 57,610), plain gate sim PAT2/PAT5 PASS with 0 Timing violation lines.
- Tried and dropped: async reset of nb/prv/hd (direct i_rst, 12 copies, 96/192 two-stage copies): +0.3-0.5% area and DC does not time RN recovery, so the release tree misses recovery in gate sim (hundreds of violations, runtime-exceeded fail). Branch final-x-resets keeps those commits.

## final-int4: ship candidate = final-gfix + dp3 + plain-flow SDC + flow (branch final-int4)
Merged in order onto final-gfix 1b53e31 (int2 + X fixes): final-dp3 91bbf4e (in_d fold, qc merge; clean), int3 SDC/syn.tcl fold (CYCLE 2.0, per-family group_path, `compile_enable_register_merging false`, two incremental passes; int3's own X-fix RTL dropped), final-flow f40a395 (`optimize_netlist -area` after the incrementals). **final-prv d8bf249 NOT merged**: 4 conflict hunks in SCE.v (dp2/t/dp3 reworked olR/shR/mxR/rmR + lwR/tsR that prv replaces with m3R/mwR/ldR/tupR); needs a rebase by its owner onto this branch.

Results (plain flow, no EXTRA_SDC, 2.0 ns): area 3,005,050 (Comb 554,749 / Seq 433,139 / Macro 2,017,162), WNS 0.00 over all groups, hold +0.07. RTL cycles PAT0 20,700 · PAT1 29,236 · PAT2 51,509 · PAT3 26,091 · PAT4 46,209 · PAT5 54,700 (PAT2+PAT5 = 106,209); six patterns PASS plain, with +SCE_DBG (0 SHADOW MISMATCH) and with `-xprop=xmerge`. Gate sim (SDF, PERIOD 2.0, plain): PAT2 PASS 51,510, PAT5 PASS 54,701, 0 "Timing violation" lines. A x T = 3,005,050 x 2.0 x 106,209 = 6.38e11.

### final-int4 + final-prv4 (ae62390, sce-ptr's rebase of prv onto int4)
Merged (no conflicts). Plain flow 2.0 ns: area **2,928,706** (Comb 483,077 / Seq 428,468 / Macro 2,017,162), WNS 0.00 over all groups, hold +0.07. RTL cycles unchanged (PAT0 20,700 · PAT1 29,236 · PAT2 51,509 · PAT3 26,091 · PAT4 46,209 · PAT5 54,700; PAT2+PAT5 = 106,209); six patterns PASS plain, +SCE_DBG (0 SHADOW MISMATCH), `-xprop=xmerge`. Gate sim (SDF, PERIOD 2.0, plain): PAT2 PASS 51,510, PAT5 PASS 54,701, 0 "Timing violation" lines. A x T = 2,928,706 x 2.0 x 106,209 = 6.22e11 (-2.5% vs int4 without prv; prv delta -76k area).

### 1.9 ns sweeps on 00e6045 (11-20)
- **Flow (40e9ea0):** autoungroup -9.4k, `set_max_area 0` -0.4k, extra incremental + `optimize_netlist -area` -1.7k, together -13.1k (2,837,587, gate PAT2/PAT5 PASS 0 violations, zero-delay clean; NOTE 11-21: that fl_best DC actually had 10 VIOLATED paths at -0.01, misreported as +0.01; every later run with this flow (g_cu_a, g_cyc_n1, g_trim_m3, g_cb_a) is 0.00 with 0 VIOLATED). `set_dont_use` on DFFHQX*/EDFFHQX*/DFFRHQX* is +1.7k: DC already relies on the fast flops.
- **NL (dropped):** with `define SCE_NL` in flist.sv, PAT2+PAT5 / area / AxT: NL 5 98,545 / 2,895,349 / +0.96%; NL 6 96,903 / 2,915,723 / -0.02% and the gate sim hangs (tsd/knx/in_ready X at c~6050, 0 violations); NL 7 96,848 / 2,949,513 / +1.08%. Each NL step costs more area than its cycles save at 1.9 ns. Run dirs: host3 `~/cvsd_final/nl{5,6,7}_19`, `fl_*`.
- **Merged 11-20 (all 1.9 ns, committed syn.tcl, gate PAT2/PAT5 PASS 0 violations, zero-delay tsd/knx/in_ready never X):**
  - 57e9316 final-cu: CU added after the DP min (+1 stage, DN 8): area 2,825,912, PAT2+PAT5 99,197, AxT 5.326e11.
  - a02f00c final-cyc: w=24k write-back pass reads nR=nck(w), orec in the chunk-6 write slot: 2,821,409, 98,941, 5.304e11. Dropped: argmin fold DN 8->6 (-128 cycles but +4.7k area, net +0.04%), S_PRE cut (no gain alone, X risk).
  - d51adde final-trim: thermometer remap (dlf gone), EB as 8-deep shift register, V_rd/P_se derived: 2,797,846, 98,941, 5.260e11. Dropped: lm_eq/lm_gt as wires + wpR 48->24 (worse in DC), fkl_n g_rpz pre-compare (hold fail). Intermediate commits 13ce7f2/9fa2dd3 miss DC by 0.01-0.03 alone; only the head is verified.
  - Consults for this round: exp/consult/{fable3,gpt3,neon3,argon3}.md (argon's S_OUT overlap -2,159 is wrong: output is at the 32-bit port floor).
  - 0b4ccdb final-cb: checkerboard pointer layout (half h of row r in group (r+h)%2, EB/wd/deferred word/row-1 case gone, row 127 not stored): 2,794,812, 98,941, **5.254e11** (-0.11%; EB flops -6.3k but group swap / overflow selects / second address +3.3k).
  - Not done: prv as a shift FIFO. DC upper bound with no pw mux / tsR / cpR (functionally wrong RTL) is -15.2k (-0.54%); the real form needs a paced S_OUT rewrite (both reference and shadow blocks, +nC cycles first-row fill), estimated -8 to -13k. Run dir host3 ~/cvsd_final/prv5_ub.
  - prv as a shift FIFO, built (final-prv5 751130b, NOT merged): paced S_OUT, DC 1.9 re-roll with `-critical_range 0.05` on g_sq/g_tpR gives area 2,777,923 (-4.7k vs a6a42de, -0.16% A x T, inside DC noise), setup 0.00 / 0 VIOLATED, hold +0.02, xscan clean, gate PAT2 47,859 / PAT5 51,094 PASS but with 4 / 5 "Timing violation" lines on prv_reg setup (power-up X on D lands ~275 ps before CK against the [lib value] ps fall setup at ~26.6 ns, the ML_reg mechanism). A prv setup uncertainty like ML_reg's would eat the gain: dropped. Run dirs host3 ~/cvsd_final/prv5_r2, g_prv5_r2.

### L3 / L5 area levers on 65bcccf (11-21, all dropped)
Baseline 1.9 ns: area 2,782,618, setup 0.00, 0 VIOLATED, hold +0.02, PAT2+PAT5 98,941 cycles. DC is deterministic (baseline re-run identical). All variants: six patterns PASS plain, +SCE_DBG (0 SHADOW MISMATCH), `-xprop=xmerge`; cycles unchanged.

| Variant | Area | Setup | VIOLATED |
|---|---|---|---|
| L3B (inpos -> one-hot ic_oh/il_oh) | 2,784,723 | -0.04 | 22 |
| L3B+L5 | 2,784,180 | -0.09 | 25 |
| L5 (t/tN counter, pp one stage, 4b slot consts, oh1[7:0]) | 2,777,770 | -0.01 | 9 (g_mwr, g_tsR) |
| L5 + `-critical_range 0.05` on g_mwr/g_tsR | 2,784,056 | 0.00 | 0 |
| L5 sub-sets AD / CE / ACD / ACE | 2,794,999 / 2,796,299 / 2,794,935 / 2,789,549 | 0.00 | 0 |

Outcome: L3 is a wash in area and costs timing. L5 only wins area (-4.8k) when it also fails two untouched groups by 0.01; closing them with critical_range gives the area back (+1.4k vs baseline). Sub-sets are +7k to +14k. Nothing merged, no gate sim run. Run dirs host3 `~/cvsd_final/l35_*`.

## Scan-flop hold muxes (branch final-sdff, 11-21)
`ML`, `prv`, `sq` are hand-instantiated `SDFFQX1` (D = Q hold, SI = new value, SE = load enable), generate-selectable by `SD_ML/SD_PRV/SD_SQ`. `rtl_sim.f` bottom section adds tsmc13.v + `+nospecify`; the ML setup-uncertainty filter in `SCE_dc.sdc` also matches `g_ML*u_sd/CK`. At 1.9 ns, base 2,782,618: ML only 2,773,676 (-8.9k), ML+prv 2,761,893 (-20.7k, 20 unrelated setup viol -0.05), all three 2,760,900 (-21.7k, setup 0.00, 0 VIOLATED, hold 0.02). Cycles unchanged (98,941), gate PAT2/PAT5 PASS 0 violations, xscan clean.
- Merged into final-sce 11-21 with rtl_sim.f switched to `-v /path/to/cell_library/Verilog/tsmc13_neg.v` (the same file gate_sim.f uses; spec p.26 allows extra design files in the bottom section for RTL sim). Six patterns pass in plain, +SCE_DBG and -xprop=xmerge with that line (host3 run dir sd_v). A x T = 2,760,900 x 1.9 x 98,941 = **5.190e11**.
- Round 2 (11-21, dropped): T rows 2..127 as SDFFQX1 (SI = tupR ? T[j-2] : T[j+1]) 2,768,452 (+7.5k): DC already maps T to EDFFTR/MDFF cells. SDFFQXL = SDFFQX1 area ([lib value]). Remaining hold-mux flops (oacc, msave, pNr, lpv, cmn, ovrow ~100 bits) estimated ~1k total, not built. Run dir sd2_t.

## 1.85 ns (branch final-p185 f4f5f4b, merged 11-21)
Plain DC 1.85 on the unchanged RTL: +24.5k, 65 VIOLATED at -0.06 (iqr behind the k7p2 AND after SRAM Q 1.48; mwr[0] + cz; rpz `== lastk` chain). Fixes, all cycle-identical: iqr registered raw with the mask applied after the flop (k7p2d, masked wire iqm feeds cq/fixq); mwr[0] stored without cz, czm added in s1 for sU_r[0]/sL_r[1]; rpz compares rdk_p2 with a registered lastk1 = lastk + 1.
Result on c4e48ef (host3 a3): area 2,779,220 (+18.3k vs 1.9), setup 0.00, 0 VIOLATED, hold +0.02; six patterns pass in three modes; gate PAT2/PAT5 PASS at PERIOD 1.85, 0 violations; xscan clean. A x T = 2,779,220 x 1.85 x 98,941 = **5.087e11**. SDC CYCLE default now 1.85.
- Testbench `timescale 1ns/10ps` with `#(PERIOD/2.0)`: 1.85 gives 0.93 half-periods, so the simulated clock is 1.86 while "Total Time" prints PERIOD x cycles (1.85). 1.80 is exact (0.90).
- 1.80 on the same RTL (a4): 2,804,165, setup -0.11, 50 VIOLATED (g_th -0.11, g_mnr -0.07, g_tpR, g_tsR); needs g_th/g_mnr restructuring. SRAM low pulse 0.887 vs 0.90 at 1.80: 13 ps nominal margin, an APR risk.

## 1.83 ns (branch final-p180, 11-21)
On top of 82a9d5e (registered th-insert masks pmk/pmg, one-hot mnr select), all cycle-identical:
- cpR split: cpA (chunk fires that do not depend on the input) | cpB & ivR, with ivR <= i_in_valid registered alone. This takes the 1.0 ns input delay off the cpR D path (it was -0.01 in every 1.83 run).
- in_v selects last: fk_nA / fk_nB (fim_q, fic_n per in_v value) feed the tsR / cpA / cpB one-hots, and in_v picks between them.
- frl_q: rdv_d && rdk_d == lastk && nRC, registered one cycle early from rdv_p2 / rdk_p2 / (nR == nC). Checked under SCE_DBG.
- syn.tcl: the in_d hold-buffer line needs `get_pins -quiet {in_d_reg*/D ivR_reg/D}` (as two bare args it silently matched nothing). Flow tail: the n3 variant (set_critical_range 0.1 + 2 more incrementals).
Result (host3 p180_o3h = p180_o3 compile + the hold-buffer step): area 2,795,150, setup 0.00 with 0 VIOLATED, hold +0.02 with 0 VIOLATED. Six patterns pass in plain, +SCE_DBG and xmerge (p180_o1, same RTL md5 8b01507e). Gate PAT2/PAT5 PASS at PERIOD 1.83 with 0 violations; xscan clean. A x T = 2,795,150 x 1.83 x 98,943 = **5.061e11** (-0.5%). The testbench's 1.83/2 rounds to 0.92, so the simulated clock is 1.84.
- Dropped on the way: p180_f83 .. k3 (-0.01 to -0.02 on g_cpR); m1 (cpR split only) moved the wall to in_v -> tsR at -0.04; n1-n3 moved it to rdk_d == lastk -> tsR at -0.03.
- Other levers dropped this round: incremental-DP walls (corrected emulation: -10.9k cycles realistic, but +3 macros and +50-85k logic, net -1 to -5%); argmin reuse (bound -50.6k cycles, exact reuse <= 0.65%); Lever 6 batched orec at w=168 (-396 cycles, +9.6k area); 1.80 / 1.82 (-0.03 to -0.05).
- 1.82 (branch final-p182 = 1.83 head + per-lane backtrace step one-hots cM2/cP2/cM1/cP1/cZ0 registered from nL1..nR0, bl selects last). p182_r3 closed (2,803,792) but gate PAT5 hung at 1.82 and 1.83 alike, and in zero-delay sim. Cause: the step registers are X before the first pointer read, bl is X too, and DC's merged bcol D logic leaked that X into bcol at the S_DRN load (RTL ?: masks it). A sync reset on bcol/bl/bh fixed X but broke timing (-0.16, 40 VIOLATED). The fix was the tv2-qualified step registers alone (0 before the first read). p182_t3: 2,810,362, setup 0.00 / 0 VIOLATED, hold +0.02, RTL six patterns pass in three modes. A x T = 5.0608e11, the same as 1.83 (the +15k area cancels the period), with 5 ps less SRAM low-pulse margin. Not merged; gate sim not run.

## Cycle breakdown at the 1.83 head (11-22, RTL probe, host3 cyc_a)
Per FSM state (S_DP split by SRAM activity: rd = image read, wr = write-back, idle = neither):

| PAT | total | IN | OUT | DP rd | DP wr | DP idle | BT | DRN | PRE+PREP+ARG+TAIL |
|---|---|---|---|---|---|---|---|---|---|
| PAT2 (IMG00, 32 seams) | 47,854 | 6,018 | 5,000 | 30,720 | 3,165 | 194 | 2,404 | 288 | 128 |
| PAT5 (IMG01, 32 seams) | 51,089 | 6,018 | 5,000 | 30,720 | 6,276 | 183 | 2,539 | 288 | 128 |

Per pass: 31 DP passes (seam 1 is found during S_IN), 129 slots each, nR = 8 through p = 23 and 7 after. Write-back only on the pend = 4 passes (p = 4, 8, ..., 28): PAT2 128 .. 768 cycles, PAT5 585 .. 1,024 (IMG01's seams sit further left, so more chunks per row are rewritten).
Floor (peer estimate) 43,200 per pattern = I/O 11,008 + reads 128 x ceil((188 - s) / 24) for s = 1..31 (30,208) + backtrace 64 x 31 (1,984). Excess 4,654 (PAT2) / 7,889 (PAT5) = write-back 3,165 / 6,276 + lazy width lag 512 (nR follows the stored width) + BT over 64 per pass 420 / 555 + DRN 288 + PRE/PREP/ARG/idle ~320.
Write-back vs lazy depth (python model on the golden seams; wr matches the RTL exactly at NL = 4, rd is 384 lower than the RTL):

| NL | IMG00 rd + wr | IMG01 rd + wr | PAT2 + PAT5 vs NL = 4 |
|---|---|---|---|
| 4 | 30,336 + 3,165 | 30,336 + 6,276 | 0 |
| 6 | 30,848 + 2,401 | 30,848 + 4,795 | -2.0k |
| 8 | 30,848 + 1,589 | 30,848 + 2,944 | -3.9k |
| 12 | 30,848 + 821 | 30,848 + 1,920 | -5.7k |
| 32 (never compact) | 31,744 + 0 | 31,744 + 0 | -6.6k |

The flop cost of NL is the T threshold array (8 b x 128 rows per pending seam = 1,024 flops, about 26k um2), measured +20-35k per NL step at NL 5-7 (section above), so plain NL growth loses.
Logic area at the 1.85 head (a3; the design is one flat module, so this is per register family): flops 429.7k (11,933 cells), combinational 401.9k. Largest flop families: g_ML 2,880 bits 92.9k; g_prv 1,536 bits 51.3k; T 896 bits 23.4k; sR_r / sU_r / sL_r / mnr / bs2 360 bits each, 15-17k each (DFFHQX4/X8 for timing); mwr 14.2k; cwr 10.0k; g_sq, cuB, qdl, qcu, qdr, Ur, iqr 7-9k each.
- Consult round 8 (Fable 5.2, GPT xhigh; answers in exp/consult/fable8.json, gpt8.md): -8k cycles at a net >= 5 % is not realistic. Corrections to the question: T already holds base-3 steps (5 b per 3 seams per row, ~5.6k um2 per pending seam); the measured NL cost is the hs insertion sort (quadratic), tcnt and the (NL+1):1 cq/fixq muxes. The 4 spare image bytes per row hold the pointer overflow (orec), so there is no spare SRAM.
  - Fable, top pick: sorted-delta T. Adjacent rows' sorted thresholds differ by at most 1 per rank, so store th(r+1) - th(r) per rank as a trit. Forward walk th += delta during DP (removes tc/tanc/hs/tins/th0 and the nR >= NL limit); the BT pass re-encodes with the new seam inserted. NL 12: -6.4k cycles, ~+79k um2, net ~-3.9 % (-2.8..-4.9); NL 8: -4.7k, ~+40k, ~-3.3 %. 4-6 days.
  - GPT, top pick: compact once after seam 24, spill seam history groups into pointer SRAM, prefetch row 0 during DRN. -8.0k cycles, +78..126k um2, -4.0..-5.5 %. 10-15 days, high timing and X risk.
  - Both: hiding write-back in idle bank time is dead (DP slots are 100 % busy, BT idle ~78 cycles per pass); BT/DRN/lag trims give <= -0.4k realistic.
  - Checked in python on the golden seams (scratchpad cyc/lemma.py, rt.py): the +-1 rank lemma holds with up to 32 pending seams (max |delta| = 1 on both images), and out[O] = stored[O + #{t <= O}] reproduces the golden output with all 32 seams pending.
- Read-network cost (standalone rnet.v, out[O] = win[O + #{t_k <= base + O}], registered in/out, DC 1.83, host3 rnet_a): comb 15.0k (NL 4), 35.4k (NL 8), 46.6k (NL 12), i.e. ~4-5k per added rank, under the 14k stop line. NL 8 / 12 miss 1.83 in one stage (-0.20 / -0.28), so the network needs one more pipeline stage (~+7k flops, +1 cycle per pass). Revised NL 12 sorted-delta estimate: -6.4k cycles, ~+85-95k um2, net ~-3.3 to -3.7 %.
- Row packing (rows contiguous in SRAM, reads ceil(128 w / 24) instead of 128 ceil(w / 24); model final/tools/cycmodel/pack.py): each compaction shifts every later row, so it rewrites the whole image. PAT2 / PAT5 vs the aligned layout at the same NL: NL 4 +1,749 / -1,338; NL 12 -434 / -1,525 (-2.0k); never compact -651 / -651. DP lanes are column-aligned, so a chunk holding the end of row i and the start of row i+1 needs a per-pass lane rotation by (w mod 24) on the ML / prv feedback path (the M loop, the tightest path): ~+40k for the rotators, plus row-boundary control, ~+60-80k in all. Net ~0 or worse, so dropped.
- Stack estimate (NL 12 sorted-delta + row packing + period toward 1.774): realistic ~4.85-4.9e11 (packing ~0 net, period measured flat: 1.82 tied 1.83). Optimistic gross (every cycle and period gain, the estimated area) 5.061e11 x 0.883 x 1.057 = ~4.72e11. 4.5e11 is not reachable on this architecture.

## Sorted-delta T (branch final-nl12 fc97b58, dropped 11-22)
Implemented by the plan above: per-rank delta trits in T, forward walk th += delta during DP, pipelined BT re-encode, NL-wide read network (the NL > 8 fix-lane fix is in 81d46ad). RTL: six patterns pass at NL 4 (plain, +SCE_DBG and xmerge), NL 8 and NL 12 (SCE_DBG). Cycles PAT2+PAT5: NL 4 99,135 (+96 per pattern: S_PREP waits ~3 cycles per pass for the re-encode), NL 8 94,514 (-4.5 %), NL 12 92,732 (-6.3 %), matching the model.
DC 1.83 (host3 nl8_s / nl12_s, RTL md5 37ee82bc): NL 8 2,947,524 (+152k), A x T 5.098e11 (+0.7 %); NL 12 3,097,975 (+303k), 5.257e11 (+3.9 %). Both still had 115 / 125 "increase significant digits" VIOLATED lines; hold was clean. Break-even areas: 2,926k (NL 8), 2,982k (NL 12).
Where NL 12's +303k went (comb +219k, seq +84k; comb fan-in cone area per family, host3 cone_h / cone_12, cones overlap): BT re-encode o0r/n0r/o1r/n1r/dA/dB ~99k (new); T D-logic 20.1k -> 72.1k; read network cn_r 2.3k -> 40.0k, fcn_r 0.3k -> 23.0k, cwr 7.7k -> 29.7k; th walk 24.3k (old th + tc + hs) -> 46.3k. Both the re-encode (all NL ranks for two rows per cycle to keep BT pace) and the read network (main lanes + fix lanes + count) came out about 3x the consult estimates. A rank-serial re-encode would multiply BT cycles. Dropped.

## M-loop gate for checkpoint incremental DP (11-22, stopped)
Question (consult round 9, Fable's checkpoint-row incremental DP, central 4.29e11): can the M line run a 3-cycle row slot at 1.83 ns, and what does it cost? Standalone kernels in `final/tools/mloop/` (`mline.v`, `mline2.v`, `ksyn.tcl`: same lib, wire load, latency 0.5, uncertainty 0.1 as syn.tcl; one path group per register family), host3 `mloop_c` / `mloop_d`.
Kernel: 24 lanes, lane = column mod 24 (one address per image bank); stores the pre-CU minimum mn so the loop is (pick one of 3 history entries or the full-width tap, add a cost precomputed outside the loop) -> (3-way min, ties U, L, R) -> history; L / R from lanes l-1 / l+1 with their own selects (lane 0 / 23 cross-chunk); M = mn + CU one stage later, outside the loop. Loop latency 2, slot 3.

| Kernel | Loop stage A (add) | Loop stage B (min -> H) | Comb | Seq | Total |
|---|---|---|---|---|---|
| v1 (CU add after the min in stage B, one path group) | -0.86 | -0.73 | 268k | 173k | 441k |
| v1 + CU add moved out + per-family groups (mloop_c) | -0.02 (136 endpoints) | -0.12 (all 1,080 H bits) | 367k | 204k | 571k |
| v2: compare signs in stage A as 3-operand adds, stage B select only (mloop_d) | -0.09 (signs), -0.06 (sums) | 0.00 | 477k | 214k | 691k |

Head DP it would replace (p180_o3h, cone2.tcl, cone_dp): flops mwr / sU / sL / sR / mnr / bs2 / ltl / ltr / cuA / cuB / qcu / qdl / qdr 136k; their comb cones 15-65k each (mnr 65k), roughly 200k without overlap. So the narrow M line alone is about +235k over today's DP (Fable estimated +40k), and it does not close at 1.83 in either form (about 1.93 ns would).
Re-estimate with these numbers: area 3.60M (Fable central) + 0.195M (M line over the estimate) = 3.80M; slot 3 not met -> slot 4 (+7.6k cycles, Fable's figure) -> 72.7k cycles: 3.80M x 1.83 x 72.7k = 5.05e11. With the NL 12 3x correction on Fable's other new blocks (checkpoint buffer / compare, window walker, pointer codec, backtrace map, per-bank address, chunk minima: 150k -> 450k): 4.1M -> 5.45e11. Both above the 4.6e11 stop line and above the head (5.061e11). Stopped before RTL; the other blocks were not synthesized.


## Sync reset on p / dn (no DFFR in the netlist)

Innovus writes async-reset RN checks as RECREM; the tsmc13_neg.v DFFR model checks RN with `$setuphold(posedge CK, posedge RN)` and default [lib value] / [lib value] ns limits, so the RECREM entry is not annotated and the flop goes X at reset release in post-layout sim (APR b1 at 1.90 hung). DC's own SDF writes SETUP/HOLD on RN and passes, so this only shows after APR.
- Fix: p / dn reset from a registered rq_p, kept in front of D with `// synopsys sync_set_reset "rq_p"`. The netlist has 0 DFFR, so the native Innovus SDF needs no rewrite.
- sr_a (no path-group change): 2,797,973, 10 mnr endpoints at -0.01 / -0.02. sr_b (g_mnr critical_range 0.05): -0.02, 9 VIOLATED. sr_c (critical_range 0.1): 2,801,663 (+0.23 % vs head 2,795,150), setup 0.00 / 0 VIOLATED, hold +0.02 / 0 VIOLATED, A x T ~5.073e11.
- RTL 6 patterns pass in plain, +SCE_DBG and -xprop=xmerge; gate PAT2 47,854 / PAT5 51,089 cycles PASS at 1.83 with 0 timing violations (sr_a and sr_c); zero-delay xscan shows the same known nets as the head.

## APR (Innovus on host6, final/04_APR)

Flow: `launch.sh TAG CH MARG [HALO]` sources innovus.sh and runs `sweep.tcl` (floorplan with 4 rows of 7 sram_1024x8_t13 macros in the order M / channel / M M / channel / M; 2 um VDD/VSS core ring on M7/M8; M6 vertical stripes; place, CTS, route, postRoute opt; filler; reports, GDS, SCE_pr.v, SCE_pr.sdf). `SCE_apr.sdc` is the DC sdc minus 5 lines that Innovus rejects.
- b2 (head netlist, 320 um channels, 16 um margin): die 3,051,114. The native SDF writes reset RN checks as RECREM; tsmc13_neg.v ignores them, so the DFFR flops went X at reset release. b2 passed only with a sed rewrite of the SDF, which is the reason for the sync-reset p/dn change above.
- b3 channel sweep (p180_o3h netlist): 205 and 220 um did not place (util > 100 %); 235 um -0.001 setup; 250 um was the smallest clean die at 2,740,038.
- b4 (sr_c netlist, postRoute opt 6 iterations, 4 um halo, 10 um margin): 225 and 230 um did not place; 235 um die 2,683,331 (core 2,616,094, std cells 710k without fillers, macros 1.471M), setup +0.002 / hold +0.002 with 0 violating paths; DRC, connectivity and antenna clean. 240 um: 2,701,446; 250 um: 2,740,038.
- b4 s235m10 post-sim at 1.83 with the native SDF (100 % annotated, 0 RECREM): PAT0-5 all PASS, 0 timing violations; PAT2 47,853 + PAT5 51,088 = 98,941 cycles. Score die x PERIOD x cycles = 2,683,331 x 1.83 x 98,941 = 4.859e11 (b2 ~5.52e11). Reports in final/04_APR; outputs on host6 ~/cvsd_final_apr/b4/s235m10/out.
- b5 (sr_c, HALO top/bottom and margin swept; final/04_APR now holds this run's launch.sh, sweep.tcl and reports): HALO 0 / CH 226 / margin 8 (`launch.sh h0_226_m8 226 8 0`): die 2,635,742, core 2,581,805; setup +0.001 / hold +0.006, 0 violating paths; DRC, connectivity and antenna clean; post-sim PAT0-5 PASS at 1.83 with the native SDF, 0 timing violations, 98,941 cycles. Score 2,635,742 x 1.83 x 98,941 = 4.772e11. Outputs on host6 ~/cvsd_final_apr/b5/h0_226_m8/out.
  - Smaller: CH 225 (2,631,026) passes post-sim but verifyConnectivity reports 1 dangling VDD M2 wire at the die edge (IMPVFC-94); CH 224 has 16 DRC violations (special-wire spacing to macro pins); CH 222/223 (margin 8), 220 and 215 (margin 10) do not place at HALO 0. HALO 2 needs CH 228 (2,642,817 at margin 8). Margin 8 puts the core ring on the die edge; DRC and connectivity stay clean.
  - Spec wording on area is inconsistent: p.28 says the core area is used for grading, the grading table on p.36 says layout (die) area; Time is total sim time of PAT2, PAT5 and hidden PAT7.

## RTL-level clock gating (branch final-cg, 11-22; merged into final-sce via final-cgsr)
RTL: ML / prv / sq back to inferred enable flops (SD_x = 0); syn.tcl: `set_clock_gating_style -sequential_cell latch -positive_edge_logic integrated -control_point none -max_fanout 16 -minimum_bitwidth 3`, `compile_ultra -gate_clock`, TLATNTSCA banned; DC inserts 424 TLATNCAX2.
- Gate sim problem (as in HW3): DC leaves the gated clock nets unbuffered and set_dont_touch_network keeps every gate at X2, so the SDF CK->ECK delay is [lib value]-[lib value] ns (median 1.31) even at fanout 16, and the gate sim at 1.83 hangs with ~2e7 violations (host3 g_cg_a). Fix: `set_ideal_network` on the gates' ECK pins right after the first compile (the gated nets are part of the ideal clock network like i_clk until CTS); the SDF CK->ECK is then [lib value] ns.
- An ICG_SKEW option (extra latency 0.5 + skew on the gated sinks) did not change the result at all (cg_d = cg_c to the last digit); not used.
- cg_c (the flow above): 2,742,359, but 2 g_tsR endpoints at -0.00x; cg_e (one more incremental) the same. cg_f adds `group_path -name g_tsR -critical_range 0.05`: **2,749,139, setup 0.00 / 0 VIOLATED, hold +0.02 / 0 VIOLATED**. Gate PAT2 47,854 / PAT5 51,089 PASS at PERIOD 1.83 with 0 violations; zero-delay xscan clean; RTL six patterns pass in plain, +SCE_DBG and xmerge. A x T = 2,749,139 x 1.83 x 98,943 = **4.978e11** (-1.6 %).
- Earlier hand-instantiated TLATNCAX2 version (final-icg, icg_e / icg_f) is superseded.
- Risk: post-layout. CTS must balance the 424 gated nets against the ungated flops; check post-route hold and the post-layout sim before relying on it.


## Clock gating on the sync-reset head (final-cgsr, host3 cgsr_a..i)

final-cg merged onto final-sce (sync-reset p/dn). RTL 6 patterns pass in plain, +SCE_DBG and -xprop=xmerge (cgsr_a).
- DC with the merged syn.tcl (g_mnr cr 0.1, g_tsR cr 0.05): 2,739,974 but 10 mnr endpoints at -0.01. g_mnr cr 0.15 / 0.2 / 0.3, weight 2, and an extra cr-0.2 incremental pass all left g_mnr at -0.01 (plus g_tsR / g_tpR / g_bl / g_so stragglers). mnr is not clock-gated; the min-select path ends in an INVX16/20 select net fanning out to AOI22X1 muxes.
- A post-compile upsizing ECO (X1/X2 cells on violating paths, 6 passes) made it worse (-0.02): the larger AOIs load the select net.
- Fix: per-pin setup uncertainty 0.12 on mnr_reg (SCE_dc.sdc, same form as the ML_reg 0.15 line; stricter than the clock's 0.10). cgsr_h: 2,740,695, setup [lib value] / 0 VIOLATED (endpoints too), hold +0.02 / 0 VIOLATED, 424 TLATNCAX2, 0 DFFR. 0.14 (cgsr_i) pushed other groups to -0.01.
- cgsr_h gate PAT2 47,854 / PAT5 51,089 PASS at 1.83 with 0 timing violations; zero-delay xscan shows the same known nets as the head. DC proxy 2,740,695 x 1.83 x 98,943 = 4.962e11 (sr_c 5.073e11, -2.2 %).
- Merged into final-sce 11-22: the final spec (115-1_final.pdf) and the TA package never mention latches or clock gating (HW3's no-latch rule was HW3-only), COOL Q2 was still unanswered (COOL in maintenance), and the user ruled that latches of every kind are allowed. Re-check 11-22 before the merge: RTL 6 patterns pass in plain / +SCE_DBG / -xprop=xmerge (host3 rtl_cgsr_p/d/x), DC setup min 0.00 / 0 VIOLATED, hold min +0.02 / 0 VIOLATED, post-sim PAT0-5 0 violations.
- APR of cgsr_h (host6 ~/cvsd_final_apr/b6, HALO 0, margin 8; final/04_APR on this branch holds this run's files): the APR sdc drops set_operating_conditions, set_wire_load_model, the set_ideal_network lines (i_clk and the 424 ECK pins) and set_clock_latency 0.5, so CTS builds propagated trees through the gates. CTS: one skew group, 11,992 sinks, skew [lib value] ns (target 0.119 marked not met; timing closes). Innovus clones/merges and resizes the 424 TLATNCAX2 into 187 TLATNCA X12/X16/X20.
  - CH 226 clean (2,635,742); 222 setup -0.038; 218 clean (2,603,513, post-sim pass); 217 clean (2,600,369); 216 clean; 215 setup -0.203; 214 17 DRC + dangling VDD wire.
  - g216 (`launch.sh g216 216 8 0`): die 2,596,438, core 2,542,840; setup +0.001 / hold +0.001, 0 violating paths; DRC, connectivity ("Found no problems or warnings") and antenna clean. Post-sim at 1.83 with the native SDF (100 % annotated): PAT0-5 PASS, 0 timing violations, 98,941 cycles. Score 2,596,438 x 1.83 x 98,941 = 4.701e11 (previous final-sce h0_226_m8: 4.772e11, -1.5 %).

### Two-pass APR (b7, 11-22)
The DC netlist (WLM, ~793k std cells) does not place below CH ~205. Exporting the placed, pre-CTS netlist of g216 (`save_pre.tcl`: restoreDesign place.dat, saveNetlist -excludeLeafCell; 620,569 um2 of std cells) and running the flow again on it places at CH 190-200. `sweep3.tcl` = `sweep.tcl` with ring spacing / offset from env `RSP` / `ROF` (were 2 / 2); `launch3.sh TAG CH MARG [HALO]` with RSP / ROF exported.
- m65 (`RSP=1.0 ROF=1.0 launch3.sh m65 200 6.5`): die **2,525,194**; setup +0.001 / hold +0.015, 0 violating paths; DRC, connectivity and antenna clean. Post-sim at 1.83 with the native SDF (100 % annotated, host3 apr_b7_m65): PAT0-5 PASS, 0 timing violations, PAT2 47,853 + PAT5 51,088 = 98,941 cycles. Score 2,525,194 x 1.83 x 98,941 = **4.572e11** (-2.7 % vs g216). Superseded by b9 G180a.
- Same flow, other points: c200 (ring 2 / 2) 2,535,123, setup -0.001; m55 2,518,419, setup -0.030; d190 2,496,605, setup -0.076; d187 -0.102; d185 -1.745. useful-skew / target-slack opt mode (`sweep2`) was worse.

## 1.80 ns (branch final-p180b, 11-22, host3 p180b_r1 / p180b_s1 / p180b_x1 / g_p180b_r1)
Head (cgsr_h RTL) at CYCLE=1.80 (lp_b): 2,761,918, setup -0.04, 11 VIOLATED. The failing endpoints were all g_tsR (`rdv_p2 -> frm_n -> fk_nA/B -> == e -> tsR`, 11 levels), not knx / A_J (those were met, +0.01..+0.04).
- Change (cycle-identical): `frm_r` / `frm_oh[6:0]` = `frm_n` and `frm_n && rdk_p2 - 1 == e`, registered one cycle early from rdv_p1 / rdk_p1 (same reset as rdv_p2). `fkoA[e]` / `fkoB[e]` (e = 0..7) are the one-hot fk_nA / fk_nB: `frm_r ? frm_oh[e] : (so[S_IN] && !frl_q && fim) ? inpos bit : lastk == e`. They feed tsR, cpA and cpB, which no longer decode rdk_p2 - 1. SCE_DBG checks `fkoA == 1 << fk_nA` (and B).
- DC at 1.80, syn.tcl / SDC unchanged (CYCLE env): area 2,768,638 (+6.7k vs lp_b), setup min 0.00 / 0 VIOLATED (no "increase significant digits" lines, no negative endpoint), hold min +0.02 / 0 VIOLATED.
- RTL six patterns pass in plain, +SCE_DBG and -xprop=xmerge (PAT2 47,854, PAT5 51,089 cycles). Gate PAT2 / PAT5 PASS at PERIOD 1.80 with the DC netlist + SDF, 0 timing violations. xscan: the only difference from the head is `knx[1]`, an undriven declared alias (knx_reg_1_ drives n46428 after DC renaming), not a real X.
- A x T proxy: 2,768,638 x 1.80 x 98,943 = 4.931e11 (cgsr_h at 1.83: 4.962e11, -0.6 %). APR not rerun.

## Latch file for the M line (branch final-lat, 11-22, host3 lat_head / lat_m2 / lat_new / lat_n2 / lat_dly / g_lat_m2)
Entries 2..7 of the M shift line (ML, 192 x MW) are stored in a transparent-high TLATX latch file FL (8 slots x 24 lanes, slot = push number mod 8) instead of shifting flops; entry 0 (argmin) and the shift enable stay as flops. One hand TLATNCAX2 (`u_fcg`, E = lwR && pc == slot) per slot and 2 lanes; the slot written in a cycle holds entry 8 (never read). Reads: a registered one-hot tap `tpP` per 4 lanes selects the slot (8:1 AND-OR instead of 6:1; lane 24 reads entry e-1), `ifl` registers the in-flight count so the tap adder is off the setup path. Width-generic (MW).
- syn.tcl: `set_dont_touch` + `set_ideal_network` on the ECK pins of `*u_fcg*`; `set_false_path -from g_ML*r_reg* -through <FL latch Q>` (the D -> Q borrow path is never used, the slot is not read in its write cycle). RTL sim has `assign #0.2` on the latch Q (zero-delay race); DC ignores it.
- RTL, 6 patterns, plain / +SCE_DBG / -xprop=xmerge: PASS, cycles identical to head (PAT2 47,854, PAT5 51,089); DBG shadow shift register check clean.
- DC at 1.80 (same flow, head re-run: lat_head 2,768,638): ML latch (lat_m2) 2,748,668 = -19,970; setup min 0.00, hold min 0.02, 0 VIOLATED in timing_max / timing_min. Gate PAT2 / PAT5 at PERIOD 1.80 PASS, 0 timing violations; xscan nets = the known knx / tsd / o_in_ready.
- Dropped: prv as latches (lat_n2, lat_new): 2,753,333 / 2,754,854 (+4.7k / +6.2k vs ML-only), 22 / 21 VIOLATED; DC upsizes the prv latches to X2/X4 and buf/inv grows more than the flop saving. Its RTL passed (also with Q delayed by 9 ns) but it is not in the deliverable.
- The first ML+prv run (lat_new) had tpP at -0.16 through the tap adder; `ifl` fixed that, the prv area loss stayed.
- Risk: post-layout. CTS on the 96 ICG nets and latch hold / time borrowing are not checked beyond SDF gate sim.

## 11-bit M line with per-row normalisation (branch final-m10, 11-22, host3 m10_a..m10_ae, g_m10_ab)
The M line (ML / FL latch file / mwn / msave / mwr / bs2 / mnr sums) is `MW = 11` bits (one localparam; sums use `IW = MW + 1`) instead of 15. Exactness comes from storing each row relative to a lagged row minimum: row i is stored as `min(2^MW - 1, best - d_i)`, `d_i = max(0, m_{i-2} - d_{i-1})`, `d_1 = d_2 = 0`, `m_r` = min of the stored row r (column 0 without its cz, pad excluded). Every candidate of a row carries the same offset, so the per-row argmin / tie order (U, L, R) and the bottom-row leftmost minimum are unchanged; the cap only clips values that can no longer win (edge lanes mask the missing L / R candidates, so pad values never compete).
- RTL: `dsub` (d_i) is loaded when chunk 0 of row i is at qa and subtracted from `cuA` at s1 (`cuB = cuA - dsub`, IW bits); `bsat` saturates the new M at 2^MW - 1. `rm` is a running min of the argmin stream `yv`; `mt0` / `mt1` hold the finished-row min by row parity (row i - 2 has the parity of row i). The load of `dsub` subtracts both parities ahead of the late `qarow[0]` select (a registered variant is wrong: m_{i-2} lands only just before row i at small nC).
- "prev" normalisation (subtract the min of row i - 1) is exact too but has no pipeline slack; lag-2 is what the RTL does. `final/tools/mwidth.py [bits] [lag2|prev]` checks both against the golden model on IMG00, IMG01, noise, stripes, three pure 0/255 random images, a mixed one and a checker, 32 seams each: 11 bits exact, 10 bits fails the 0/255 images (see LEMMAS.md).
- Pitfall: `f6` is the 15-bit pair-flag vector of the argmin tree, not an M value; narrowing it with MW silently makes yv 0 and column 0 wins the argmin.
- Timing: the new `dsub` path was -0.04 at 1.80; the latch-file tap path (`lwR[0] -> tap adder -> tpP`) was -0.09 with MW = 11 although it does not depend on MW. Fixed with a private copy `lwT` of `lwR[0]` and a registered `pcA = pc + lwT - 1` (tp_i = pcA - tap_n), plus `g_mnr` critical_range 0.25 in syn.tcl (without it 11-20 `sL_r -> mnr` endpoints stayed at -0.02).
- RTL, 6 patterns, plain / +SCE_DBG / -xprop=xmerge: PASS, cycles identical to head (19,846 / 27,652 / 47,854 / 24,594 / 43,500 / 51,089); 0 HAZARD / MISMATCH lines in the DBG logs (the DBG check "M HAZARD dnorm" asserts the finished-row min is ready when dsub loads).
- DC at 1.80 (m10_ab, on final-sce c874eaa): area 2,695,462 vs 2,748,668 for the 15-bit latch head (lat_m2) = -53,206 (-1.9 %); setup min 0.00 / 0 VIOLATED, hold min +0.02 / 0 VIOLATED. Data points: before the merge, 1.83 on the older base 2,683,096 (-57.6k vs 2,740,695) with -0.06 setup; merged base without the fixes m10_q 2,691,089 with -0.09 (tpP), m10_w (lwT only) -0.05 (pc -> tpP).
- Merge check (main session): zero-delay xscan of the m10_ab netlist (zd_m10_ab) shows only the known knx / tsd / o_in_ready nets with no X windows. Gate dir g_m10_ab: PERIOD 1.80, SDF annotated, PAT2 47,854 / PAT5 51,089 PASS, 0 timing violations.
- Dropped on top of m10: cufold (CU folded into the qa move costs, branch final-cufold). v1 (5-operand s1 sums): 2,743,759, -0.18. v2 (qa holds |R-L| and the two whole move costs, s1 stays 2-operand): 2,800,897, -0.83 with 84 VIOLATED, all cwr -> qdl / qdr. Two abs-diffs and a 4-term sum do not fit one stage at 1.80. RTL passed in all three modes for both.
- **Reverted 11-22 (user ruling: no width that is not proven exact).** GPT round 10 built a legal image on which MW 11 (lag-2 normalisation) picks a different seam than the golden model (reproduced with tools/mwidth.py; MW 12/13/15 exact on that image). The only proven-exact width is the old un-normalised 15 bits: a winning-path cell holds M <= m_127 <= 127 x 255 = 32,385 < 32,767, so it never saturates. RTL and syn.tcl are back to c874eaa (lat_m2: 2,748,668 at 1.80, gate PAT2/PAT5 and xscan verified). The m10 RTL stays on branch final-m10 for reference.

## APR of lat_m2 at 1.80 (host6 b9, 11-23)
Pin-side ring band rows: `sweep6g.tcl` cuts rows only on the macro's pin side (`MX cutRow [a b c d-9.2]`, else `[a b+9.2 c d]`), so std cells sit in the 9.2 um pin band under the M3 ring; full band rows are unroutable (M3/M4 rings), shared VDD rings (4 um overlap) give inherent DRC. 8 CPUs (license cap), 3 postRoute opt loops; the full flow runs in ~26 min, post-sim ~2 min. `tools/apr2post.sh RUN [OUT]` chains GDS -> summary -> md5-checked copy to host3 -> post-sim PAT0-5.
- **FL latch window in post-sim.** tsmc13_neg.v TLATNCA* has only `(posedge CK *> ECK)`: no negedge path delay, so in VCS the ICG output falls with CK while it rises ~[lib value] ns late. The FL latch is transparent ~[lib value] ns, not the ~[lib value] Innovus sees. P180 (Innovus-clean, borrow checks at slack 0.000) hung in post-sim with 322/328 $setuphold on g_FL G (ML D at G-open + 0.35..0.47, setup [lib value]); [lib value] uncertainty changed nothing. Fix: `set_clock_uncertainty -setup [lib value] [get_pins g_FL_*/G]` in SCE_apr.sdc for the whole flow (post-route-only fix-ups left setup at -0.02..-0.07).
- **G180a** (`SDC=in4a SW=sweep6g RSP=1.0 ROF=1.0 launch6.sh G180a in 180 6.5 0`, then `finE.tcl`: one M4 short to an SRAM pin, net FE_OFN894_n36784 deleted and ECO-routed): die **2,449,054**; setup 0 violating paths (WNS 0.000), hold +0.019; DRC, connectivity, antenna clean. Post-sim at PERIOD 1.80 with the native SDF (host3 ps_G180aoutE): PAT0-5 PASS, 0 timing violations, PAT2 47,853 + PAT5 51,088 = 98,941 cycles. Score 2,449,054 x 1.80 x 98,941 = **4.362e11** (-4.6 % vs m65). Superseded 11-24 by R18s outM6 (G180a's SDC carried hold uncertainty 0.05, a relaxation of the TA 0.1; under 0.1 it re-closes only to setup -0.023, outH5).
- Other points with the 0.40/0.45 SDC: G180b (0.45) setup -0.088, G184b -0.047, G176b -0.045 (2 DRC); all passed post-sim. Without the latch fix: P176 -0.022, R176/R178 (CH 176/178) -0.002..-0.336 or DRC, so CH 180 is the edge for this netlist.
- Period below 1.80 (k160b / k170b, lat_m2 at 1.60 / 1.70 in DC): 2,853,509 WNS -0.25 / 2,807,852 WNS -0.10; the logic, not only the SRAM low pulse, sets the floor, so a shaped SRAM clock (round 14) is not worth it alone.

### P floorplan closure batches and the APR fleet (11-23)
- P floorplan (`sweep6p.tcl`, rings over the macros, die ~2,407k, -1.7 % vs G180a): DRC and post-sim pass in some runs, but postRoute setup lands at -0.01..-0.15. Q180a-f (TS 0.10 / mem path group / CCOpt useful skew / postRoute useful skew / GAP 0 / all) closed nothing: best setup -0.014 (Q180a, 25 DRC), Q180e post-sim clean but -0.069 and 7 M4 SRAM-pin shorts (the kind `finE.tcl` fixed on G180a).
- Post-sim failures in Q180a/b/d/f were millions of SRAM `$width` (negedge CLK, limit [lib value] ps) violations, not mismatches: CTS CLKINVX6/X8 stages skew the rise/fall delays so the SRAM CLK low pulse is 878-[lib value] ps. `tools/duty.py NETLIST SDF` computes it from the SDF (matches VCS to 1 ps on Q180a) and `apr2post.sh` prints it before post-sim. Innovus `report_constraint -check_type pulse_width` flags every run, G180a included (-0.115), so it is not a usable gate. `sweep6q.tcl` (= 6p with 6 DRC-repair loops) runs take `CX='set_ccopt_property inverter_cells {CLKINVX12 CLKINVX16 CLKINVX20}'`.
- Innovus also runs on the lab hosts (host2, host4, host1, host5; Ubuntu): `~/cvsd_final_apr/invenv.sh` adds the RHEL9 libs Cadence ships (`tools.lnx86/lib/64bit/RHEL/RHEL9`), libXp/Motif/ncurses5/jpeg62/pcre2-16 copied from host6 to `~/.local/lib/xp`, and preloads Ubuntu's libstdc++ (Cadence's gcc-12 one is too old for libheif). `b9/launchd.sh` = `launch6.sh` with that env and no xvfb; the APR kit (b2 library/sram/mmmc, b9 in, in4a, sweep6p/q) sits in both NFS homes. Same CIC license pool (license-host, 240 invs), 8 CPUs per run. host7 (48 cores) cannot reach license-host:PORT. `AH=host tools/apr2post.sh RUN` post-sims a run from any APR host. Time per run: APR ~37 min (postRoute opt + DRC repair ~24 of it), post-sim ~6 min (PATs in parallel).

### Deliverable R18s outM6 (11-24): -3.0 % vs G180a, TA SDC with hold uncertainty 0.1
- Flow: `SDC=in4ah SW=sweep6r rlaunch.sh launch6.sh "R18s 180.39 0 4 0.02 1"` on host6 b9 = CH 180.40, GAP 0, OVX 4 (macro columns share the VDD M4 ring, width 1876.8), setup target 0.02, CTS inverters CLKINVX12+ and `duty_eco.tcl` after CTS. Routed: one path od_reg_23_ -> o_out_data[23] at -0.006.
- ECO (`finM10.tcl`, SRC=pr, `eco_R18s_M6.txt`): od_reg_23_ DFFQX2 -> DFFQX4 and FE_OFC3195_n49596 INVX3 -> INVX8 (the od_reg_23_/D driver). DFFHQX4 on od_reg_23_ was worse (-0.028: larger setup moves the miss to D).
- Signoff: die **2,375,409** (1876.80 x 1265.67); setup WNS 0.000 with 0 violating paths in every group (default +0.014, reg2cgate +0.021), hold +0.010; DRC, connectivity, antenna clean; SRAM CLK low pulse min [lib value] (tools/duty.py). Post-sim at PERIOD 1.80, native SDF (host3 ps_R18soutM6): PAT0-5 PASS, 0 timing violations, PAT2 47,853 + PAT5 51,088 = 98,941 cycles.
- Score 2,375,409 x 1.80 x 98,941 = **4.230e11** (-3.0 % vs G180a). Reports and scripts in 04_APR; GDS/netlist/SDF on host6 ~/cvsd_final_apr/b9/R18s/outM6 (SCE.gds sha256 a410f253..., SCE_pr.v 2ffd5d59..., SCE_pr.sdf cdbb803b...), DB R18s/DBS/outM6.
- **TA-compliance audit (11-24, against every page of 115-1_final.pdf).**
  - ANTENNA blocker (fixed): NanoRoute inserted 7 `ANTENNA DIODE_*` instances into SCE_pr.v; tsmc13_neg.v has no ANTENNA module and the TA post_sim.f may only be edited below the marker (memory files, defines), so the TA post-sim would not elaborate. Our post-sims had been adding `./antenna_cell.v` in the locked section. Now every saveNetlist excludes `ANTENNA` too (diodes stay in the layout; no logic, no SDF delay arcs, only 7 INTERCONNECT lines to `DIODE_*/A`, like the excluded fillers; spec p.31 defines the LVS report as Innovus SCE.conn.rpt on the DB, so the netlist export does not enter LVS), and `tools/apr2post.sh` uses the TA post_sim.f (`~/cvsd_final/post_sim_ta.f`: only the library path and the SRAM line differ) and strips the diodes. R18s outM6 with that setup (host3 ps_R18sM6ta): PAT0-5 PASS, 0 timing violations, PAT2 47,853 / PAT5 51,088.
  - False path removed: the ML -> FL-latch `set_false_path` was the one relaxation left in our SDC. Re-timed without it by `reset_path_exception` in interactive mode (host6 b9 nofp2.tcl; `update_constraint_mode` would wipe the CCOpt I/O latency): setup WNS 0.000 / 0 violating paths in every group (default +0.014, reg2cgate +0.021), hold +0.010; ML -> FL D setup 0.000, hold +0.874. Identical to the numbers with it, so in Innovus it constrained nothing. 04_APR SCE_postRoute(.hold).summary and SCE_apr.sdc are now that run's (0 path exceptions); DB R18s/DBS/outM6nofp.
  - DC deliverable = lat_m2 (host3 ~/cvsd_final/lat_m2, SCE_syn.v md5 46857eba; APR input b9/in is its Innovus placement re-save via p1c212). Re-reported under the compliant SDC (`reset_design`, hold uncertainty 0.1, no exceptions; host3 lat_m2_ta/02_SYN/Report_ta): setup 0 VIOLATED (worst 0.00), area 2,748,668. Hold: 8 x -0.03 on `i_seam_num -> seam_q_reg*`, from our own `-min 0` input delay (TA SDC: 1); the spec only requires synthesis setup >= 0.
  - Checked OK: 2 um VDD/VSS core ring (M7/M8), 2 um vertical M6 stripes connected to the macro rings, follow-pin sroute, core filler, GDS, DRC/conn/antenna 0, die area = summaryReport "Total area of Chip" 2,375,409, cycles far below 2.5M.
  - Hidden-pattern stress (PAT6 8-31 seams / PAT7 32 on an unknown IMG02): 31 cases = 10 images (noise, all-0, all-255, random 0/255, 0/255 stripes period 2, h-gradient, checker, sines+noise, IMG01 flipped LR, IMG00 flipped UD) x seams {8,9,10,13,14,16,18,20,22,24,26,27,30,31,32}; generator reproduces the 6 public golden files byte-for-byte (seed 20261124). RTL and R18s outM6 post-sim (TA post_sim.f, no diodes, PERIOD 1.80): all PASS, 0 timing violations; worst 51,200 cycles (flat images at 32 seams). host3 ~/cvsd_final/rtl_stress, ps_stress.
  - Submission still to assemble: teamID_final/{01_RTL,02_SYN reports (Report_ta), 03_GATE SCE_syn.v/sdf + gate_sim.f with the SRAM line uncommented, 04_APR/{final,final.dat,Report/,SCE.gds}, 05_POST SCE_pr.v (no diodes)/sdf + post_sim.f, reports/design.spec}; design.spec periods 1.80 and APR area.
- Fleet lessons from the same batch: dies below CH 180.40 die at CTS on density (GAP 0) unless GAP 2.03 (R18i 173.02 -0.013); finX's SDCF / unconditional set_propagated_clock wipe the CCOpt I/O latency on a restored DB (fixed: HOLDU); duty_eco skips leaves shared with flops (duty_pair.tcl gives a private CLKINVX12->INVX20 pair).
