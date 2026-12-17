> Historical paths (`exp/...`, `legacy_v7/`, `~/.local/state/r1540x/...`) no longer exist in this tree; see tag `archive/pre-cleanup-1218:<old path>`. Moved docs are referenced by their new paths.

# SCE lemmas: what can and cannot shrink (11-22)

Score = die × PERIOD × (PAT2 + PAT5). Deliverable R18s outM6 (11-24): 2,375,409 × 1.80 × 98,941 = 4.230e11 (TA SDC incl. hold uncertainty 0.1). 3e11 at 1.80 x 98,941 needs a 1.685M die, below the 28-macro footprint (1.948M in DC, 1.471M LEF): only cycle or period cuts can reach it.
Checked with the golden model (`tools/model/sce.py`) on IMG00, IMG01 and stress images (uniform noise, gaussian, salt-pepper, gradient+noise, checker, stripes, blocks, sine, three pure 0/255 random images, a 0/255 + random mix). Scripts: scratchpad `mwidth*.py`, `lemmas.py`, `passdir*.py`, `breakdown.py` (to be copied into `final/tools/`).

## Proven

**L1. Row-min step ≤ 255.** min(row i) ≤ M[i-1][jmin] + CU ≤ min(row i-1) + 255, taking the U move from the previous row's minimum.
- Measured maxima: 44 (IMG00), 65 (IMG01), 184 (noise), 255 (0/255).

**L2. Per-row normalisation is free.** Subtracting a per-row constant from all of row i-1 changes no comparison, no back-pointer and not the bottom argmin. By L1, the subtracted base (the previous row's minimum) never saturates.

**L3. No adjacent R-then-L pointers.** If cell j takes R (from j+1), then M[j+1] + |U-R| < M[j] strictly, and cell j+1 cannot also take L (from j). 0 occurrences measured. The RTL already uses this: `pk` packs 12 lane-pair codes in 36 bits, 1.5 bit per cell.
- The RL-free entropy bound is 1.39 bit per cell, which is 33.4 kbit for 128 × 188. Three macros plus the image spare give only 28.7 kbit, so **4 pointer macros is the minimum**.

**L4. Frontier lower bound.** Any evaluation order of the DP keeps at least one M value and one pixel per column live, because of the cut between computed and uncomputed cells. So ML (192 entries) and prv (192 pixels) are minimal in count. Only their width and their cell type (latch instead of flop) can shrink. A wavefront order keeps 8 rows × 24 values, the same 192.

**L5. Cycle floor ≈ 86.4k for PAT2 + PAT5.** It is I/O, 31 full image reads at 24 B/cycle, and backtrace. Today's excess is about 12.5k:

| Source | Cycles |
|---|---|
| Write-back | 9.4k |
| Lazy lag | 1k |
| BT, DRN and PREP | ~2k |

## Measured (not proven)

**E1. M width 11 bits, with L2 normalisation and saturation at 2047, is bit-exact on every image above.**
- 10 bits fails on all three 0/255 images.
- 9 bits fails on uniform noise.
- The un-normalised range reaches 32,385 (stripes), so today's 15 bits are needed only because there is no normalisation.
- The in-row spread reaches 4,080 (0/255) and still gives an exact result at 11 bits, because saturated cells are never on the winning path in these tests.
- Residual risk: a hidden pattern built to defeat it. Natural images use ≤ 1,285.
- **Counterexample (GPT round 10, reproduced with `tools/mwidth.py` 11-22):** rows 0 and 21–127 zero, rows 1–10 cols 0–23 zero, rows 11–20 cols 164–187 zero, the rest `255 * (((c + 1) // 2) % 2)`. MW 11 gives a different seam (MISMATCH); MW 12, 13 and 15 are exact on it, with stored values up to 5,100. Cause: the cheap region jumps sides, so the winning path runs far above the row minimum for ~10 rows.
- **Proven safe width is 15, normalisation or not.** A path cell at row i satisfies M − m_i ≤ m_127 − m_i ≤ 255 (127 − i) ≤ 32,385 (L1), and a saturated path cell can tie with a saturated competitor. So any MW < 15 is a bet that IMG02 (hidden PAT6 / PAT7) is natural. The spec says both hidden patterns use IMG02.

**E2. Whole-pass compaction direction is dead.** The oracle over all 2^7 direction schedules gains only −308 (PAT2) and −20 (PAT5) cycles. Right shifts break 24-column chunk alignment, and that costs +128 reads per pass.

**E3. Pointer mix:** U 58–70 %, L 16–20 %, R 13–22 %. Variable-length coding is not safe for the worst case (see L3).

## Where the std-cell area is (cgsr_h)

| | DC (WLM) | Innovus pre-CTS |
|---|---|---|
| Sequential | 400.7k | 342.3k |
| Combinational | 392.4k | 278.3k (buffers and inverters 32.9k) |
| Area above X1 size (flops / logic) | 85k / 129k | 28k / 17k |

- Innovus removes most of DC's upsizing, so drive strength is not the lever. **Flops are 55 % of placed cells.**
- Sequential families in DC, k:

| Family | Area | Note |
|---|---|---|
| g_ML | 73.3 | |
| g_prv | 39.3 | |
| T | 23.2 | |
| sR / sL / sU / mnr | [lib value]–[lib value] each | mostly DFFHQX8 / X4 |
| bs2 | [lib value] | mostly DFFHQX8 / X4 |
| mwr | 14.4 | |
| cwr | 10.0 | |
| cuB | 8.6 | |
| ICG | 7.9 | |
| qdr / qdl / qcu / Ur | 7.4–7.7 each | |
| g_sq | 6.6 | |
| iqr | 6.5 | |

- The M datapath (ML, s-stage registers, mnr, bs2, mwr and the argmin tree) is about 180k of the 400k sequential area.

## What follows

| Lever | Basis | Est. placed-cell delta | Status |
|---|---|---|---|
| M 15 → 11 bit + row normalisation | L1, L2, E1 | about −45k flops, −15k logic | agent final-m10 |
| ML / prv / sq as latches | L4 | about −35k (TLATX1 [lib value] vs DFFQX1 [lib value]) | agent final-lat |
| PERIOD 1.83 → 1.80 | | −1.6 % score, +6.7k DC | done: final-p180b 7dc3718 |
| Pointer macros 4 → 3 | L3 | impossible | |
| Fewer ML / prv entries | L4 | impossible | |
| Compaction direction | E2 | dead | |

**Budget for 4.0e11 at 1.80 ns, 98,941 cycles:** die ≤ 2,246k, i.e. about 410k placed std cells at density 0.86 (today 620k). The two running levers give about −95k, which projects to ~4.3e11. The rest has to come from more sequential area, about 9,000 pipeline flops:
- pulsed latches, about −8.5 µm² each before hold fixes;
- fewer pipeline ranks;
- or cycles, by narrowing write-back (9.4k excess).

## Round 11 (11-22): is 3e11 reachable?
- Budget at 1.78 ns: die x cycles <= 1.685e11, i.e. 96.1k cycles at the 1.754M macro-only die, 68.8k at 2.45M.
- Astra bound for raw full scans with stored directions (perfect packing, zero compaction traffic): 600k placed logic gives 3.085e11 at 1.78; break-even is 546k placed logic (today ~620k+).
- Fable candidate A (pointer-anchored incremental DP, exact by fallback): gate replay (`exp/consult/fable11.md` script) needs full-width fallback on 22-31 of 31 seams at G <= 24 (IMG00), 13-31 (IMG01); cycles 42.7k-58k per pattern, worse than today. Dead.
- Astra checkpoint designs (37 or 32 macros): 4.6-6.0e11. Dense 8192x8 image: >= 1.4e12.
- Verdict: no provably exact design below 3e11 found by Fable 5.2 or GPT-6.2 Astra; realistic floor of the full-read family ~4.0e11.

## Rounds 13-15 (11-23): big-cut candidates, measured
- Shaped SRAM clock (fable14a, astra14a): legal, SRAM interface reaches ~1.56-1.64 ns (CEN setup [lib value], CLK->Q [lib value], output ports 1.75 are further walls), but lat_m2 logic itself fails in DC at 1.70 (2,807,852, +59k, WNS -0.10, 97 VIOLATED) and 1.60 (2,853,509, +105k, WNS -0.25). Dead alone.
- Astra vertical cuts (astra13b lever 2): replay 93,117 cycles at a 4-clock row the M loop cannot do (6-clock: 98,653). Dead.
- Lever 1, in-place deletion markers (fable14b/fable15a, final/exp/lever1): python model 91,839 cycles (-7.18 %), exact on 6 patterns + 14 stress images; rd_path.v passes its VCS vector test. Kill test (host3 l1k, rd_syn.tcl at 1.80): rd_path 389,757 vs rd_old 191,677 = **+198k DC, WNS -0.38** (Fable estimate +47k; kill line +110k). Net even after the FL saving ~+155k DC = +5.5 % score. Dead. Consult area estimates ran 4x low again.
- Standing barriers (on top of lever 1, 84,988 cycles) need lever 1's read path: dead with it.
- Remaining >= 8 % lever: I/O at 0.9 ns with the engine on clk/2 (-11 %), needs a TA ruling on the SDC I/O delays.
