---
title: "CVSD Final Project Report: Seam Carving Engine (team055)"
note: "DRAFT, 2026-12-18 (v23.1 numbers and v23.1 images). Not submitted. Facts from docs/report/shots231, docs/acceptance, exp/o2/lim158, exp/o1/r97_seal/v23 (v23 seal evidence), NOTES.md and exp/goal/LEDGER.md."
---

# 1. Algorithm Design

## 1.1 Problem and cost model

The engine receives a 188 × 128 8-bit image (4 pixels per input word) and removes `i_seam_num` (8 to 32) vertical seams one at a time, using forward energy. For each seam it computes, with wrapped neighbours U = p[i−1][j], L = p[i][j−1], R = p[i][j+1]:

- CU = |R − L|, CL = CU + |U − L|, CR = CU + |U − R|;
- M[i][j] = min(M[i−1][j] + CU, M[i−1][j−1] + CL, M[i−1][j+1] + CR), with tie priority U, L, R;
- the seam is traced back from the leftmost minimum of the bottom row.

The score is AT = (PAT2 + PAT5 cycles) × clock period × die area. All three factors were treated as one product, so every change below was judged by its effect on AT, not on cycles or area alone.

## 1.2 Analysis of the straightforward schedule

A direct implementation recomputes the full M matrix for every seam. With 24 image bytes read per cycle, one row takes ⌈w/24⌉ cycles, where w is the current width. A per-pattern lower bound for this style of design is about 43,200 cycles: 11,008 for input and output, 30,208 for DP reads (128 · ⌈(188 − s)/24⌉ for s = 1..31) and 1,984 for the backtrace (64 cycles per pass). The remaining cycles in an early version came from three sources:

- writing each shrunk row back to SRAM after every seam;
- the lag between the stored width and the logical width;
- backtrace and argmin overhead.

Alternatives that were evaluated and rejected:

| Option | Reason it was rejected |
|---|---|
| 3–4 × `sram_8192x8` macros | Only 3 B/cycle; about 4× worse AT |
| 48 image banks | Half the DP cycles but twice the SRAM area; the I/O floor (~11k cycles) stays |
| Incremental M recompute (only ~10–13% of M changes per seam) | Needs about 385 Kb of M in SRAM; at least doubles the area |
| Narrower M (11-bit, per-row normalised) | A legal counter-example image chooses a different seam. M stays 15 bits, which is proven exact: a winning-path value is at most 127 × 255 = 32,385 < 32,767 |

## 1.3 Improvements

All improvements keep the output and every internal seam decision identical to the golden model.

**Pipeline overlap.** The DP of seam 1 is built from the input stream as rows arrive, which removes one full DP pass (−1,152 cycles per pattern). The last chunk read of a row is forwarded straight into the current-row buffer, so no extra slot is needed.

**Lazy compaction (NL = 4).** A removed seam is not written back to SRAM right away. Each row keeps up to four pending seam columns as sorted thresholds t, and the read path produces out[O] = stored[O + #{t ≤ O}]. A new seam column is inserted into the thresholds during the backtrace. A write-back pass happens on every fourth seam, and the output pass drops all pending seams on the fly. On the early RTL, PAT2 + PAT5 went from 123,307 to 107,533 cycles (−12.8%) from NL = 1 to NL = 4. Larger NL was measured and rejected because the threshold and read-network logic grew about 3× faster than estimated (NL = 12: −6.3% cycles, +303k µm²).

**Left skip (LSK).** When the new seam lies right of column 98, the DP values in the left columns do not change. In those passes the engine skips chunks 0..2 (columns 0..71) and restarts from a stored checkpoint of the M values at the boundary. `LSK_WRP` extends this to write-back passes (−768 cycles).

**Second skip regime (C6).** A second left-skip boundary is used at stored widths 164 and 160 (passes 25–27 and 29–31). A skipped row reads chunks 1..6. The checkpoint (M at column 47, direction and overflow bits) is kept in unused words of the pointer macros, so no extra memory is needed. Model estimate: −889 cycles.

**Right skip (R-Skip).** This is the mirror image of LSK on the right side. A write-back pass seeds stored column 72, and the skip prefix moves left by one lane per pending seam. Right and left skips seed and consume in disjoint passes and share four image banks. The first timing-clean version reduced PAT2 + PAT5 by 1,375 cycles (−1.51%).

**Timing-driven RTL (a14c).** The final RTL adds direct flip-flop-to-enable paths and data enables. It returns hand-instantiated flip-flops to behavioural code so that DC can still retime those cones. Relative to the v20 RTL, PAT2 + PAT5 drops from 91,155 to 90,026 cycles (−1.24%).

# 2. Hardware Implementation

## 2.1 Memory organisation

The design uses 28 `sram_1024x8_t13` macros and no other memory.

| Store | Macros | Organisation |
|---|---|---|
| Image | 24 | Column j → bank j mod 24, address row · 8 + ⌊j/24⌋. A full row is 8 addresses (1024 words = 128 rows × 8, an exact fit), and one cycle reads 24 pixels. |
| Back pointers | 4 | Quarter checkerboard: a quarter is 6 columns (3 lane pairs); its pointers take 3 × 3 = 9 bits, 8 in a pointer macro and 1 overflow bit in an image bank. Rows are grouped in fours; one read at the same address on all four macros returns the pointers of 4 rows, so the backtrace advances four rows per pointer read. |
| Overflow bits (`orec`) | — | The ninth bit of each quarter byte, kept in the spare byte (word 7 of the row) of image bank 20 + M, where M is the pointer macro holding the byte; bit k = chunk |
| Skip checkpoints | — | Kept in unused pointer-macro words |

The macros take 1,470,781.7 µm², which is 54.9% of the die.

## 2.2 DP datapath

- **Lanes.** The DP processes 24 columns per cycle, one per image bank.
- **Pipeline.** The datapath is an elastic pipeline q0 → qa → s1 → s2 → s3 that advances only when a slot fires.
- **Stage split.** Stage s1 registers the three candidate sums U, L and R. The three-way compare (U, L, R tie priority) is combinational logic after the s1 registers; its result is registered at s2 into `winbase` (the winning sum) and the flags `ltl`/`ltr`, and the new M chunk is pushed into the M line. Stage s3 forms the pointer codes and writes them to the pointer macros.
- **M line.** The previous M row is a shift line of whole chunks: ML (entry 0) followed by three FL stages, 24 lanes of 15 bits each, shifted when a chunk leaves s2. The pipeline holds four chunks in flight, so the chunk above is always read from the fixed entry nC − 5 (nC = chunks per row).
- **Slot schedule.** Each row slot interleaves image reads, write-back of row i − 1 and the per-slot constants. Wrap neighbours come from a small head buffer that holds the first pixels of the row and the last pixel.
- **Read network.** The lazy-compaction network shifts each lane by the number of pending thresholds at or below its position (up to 4). The last lanes of a chunk are patched from the next chunk.

## 2.3 Argmin, backtrace and output

The bottom-row argmin is streamed: each row-127 chunk is reduced as it leaves s2 (12 pair compares, 6 group winners, 3 finalists, then a running minimum that keeps the leftmost on ties), and the last chunk finishes in a 9-cycle drain. The backtrace has four stages: pointer address, SRAM Q, a composite stage and lane decode. One pointer read serves a group of four rows: the composite stage resolves the chain of the four rows for each of the 6 start lanes, and the decode stage picks the lane and steps. It produces one seam column per row and inserts it into the threshold array of that row. When a pointer leaves its quarter, the group is re-read at the neighbouring quarter. The output stage streams the final (188 − n) × 128 image in 4-pixel words and drops every pending seam on the fly with the same threshold logic.

## 2.4 Clocking, reset and implementation flow

**Synthesis.** Synthesis uses the TA `syn.tcl`, changed only in the allowed lines 46–50: a CYCLE 1.90 tighten/restore step, `set_dont_retime` on selected cells, a temporary uncertainty that is restored to 0.1, and `set_min_delay` for hold. The submitted RTL defines `R370_NOICG`, so it instantiates no clock-gating cells or latches: it contains only enabled flip-flops, and every clock gate is inserted by DC (`-gate_clock`, TLATNCA cells only). Final DC timing is met: setup +0.01 ns, hold +0.09 ns.

**Placement and routing.**

- *Floorplan.* The 28 macros sit in 4 rows of 7, with two standard-cell channels between the macro rows. Neighbouring SRAM GDS outlines are at least 0.6 µm apart; none overlap.
- *Timing setup.* The APR flow is SI-aware (`SIAware true`, `setSIMode -setup_slack 3 -hold_slack 3`). It uses the TA SDC at CYCLE 2.90 with propagated clocks and no custom path groups. The SDF is written at the final APR CYCLE.
- *Post-route ECO.* The 97-row database (placement seed 8650, CTS leaf transition 0.15 ns) is closed at 1.600 ns by an Innovus ECO in several rounds. The data side resizes and swaps pins of equivalent cells and buffers non-critical fanout. The clock side is small: five clock buffers each inserted in front of a single flip-flop clock pin, one sibling clock inverter that gives one flip-flop its own clock branch, and three same-family flip-flop size changes. No SRAM clock pin, clock-gating cell or clock latency command is involved. Apart from these declared cells and the reroute of three clock nets with unchanged pins, the clock tree is identical to the placed-and-routed database: 798 clock nets and 11,135 clock cells and sinks, with routes, pins, positions and masters compared.

# 3. APR Results

## 3.1 Layout

![Full chip, all layers (Innovus, final database).](../../o3/report231/full_chip.png)

![Placement view with routing and power hidden: 28 SRAM macros in 4 rows × 7 columns and two standard-cell channels.](../../o3/report231/full_chip_placement.png)

![Zoom on the lower-left corner: pointer macro G_PTR_0, image macros G_IMG_0 and G_IMG_2, the standard-cell channel and I/O pins.](../../o3/report231/sram_zoom.png)

| Item | Value |
|---|---|
| Die (= core) | 2016.18 × 1327.99 µm = 2,677,466.878 µm² |
| Macros | 28 × `sram_1024x8_t13`, 1,470,781.712 µm² (54.93%) |
| Standard cells | 64,330 instances; 676,595.5 µm² without fillers, 721,651.3 µm² with fillers |
| Core density | 81.89% (std cells + macros) |
| Rows / pitch | 97 rows; 0.6 µm minimum gap between SRAM GDS outlines |

## 3.2 DRC and LVS

| Check | Tool | Result |
|---|---|---|
| DRC (signoff) | ICV `ICV13S_8M.drc.rs` | Clean: 0 rules violated |
| LVS, design level | ICV `ICV_LVS.rs` | 64,358 instances, 52,488 nets and 79 ports matched; 0 unmatched |
| LVS, SRAM black box | same run | Raw verdict FAIL only on `SRAM_1024X8_T13` (SRAM is a black box): 31 schematic and 83 layout ports unmatched |
| SRAM connectivity | DEF vs ICV netlist | 28/28 macros, 812/812 signal connections, 56/56 power/ground checks consistent |
| DRC, connectivity, antenna | Innovus | No violations |
| SRAM overlap | Innovus | 0 overlaps, minimum gap 0.6 µm |

![ICV DRC summary on the final GDS: clean, 0 violations.](../../o3/report231/drc_result.png)

![ICV LVS summary, final GDS vs post-route netlist with the SRAM as a black box.](../../o3/report231/lvs_result.png)

The LVS mismatch is limited to the SRAM black-box ports. The design-level compare is clean. IC Validator also reports two text-short entries, VDD with `VDD:` and VSS with `VSS:`; in each pair both labels name the same supply net.

## 3.3 Timing and equivalence

| Item | Result |
|---|---|
| Post-route STA, CYCLE 2.90, SI-aware | Setup WNS +0.363 ns, hold WNS +0.005 ns, 0 violating paths |
| Formality, synthesised vs post-route netlist | 10,932 passing, 0 failing, 0 aborted compare points |
| Post-layout simulation at 1.600 ns (SDF) | PAT0, PAT2 and PAT5 pass with the golden cycle counts; 0 timing-check violations after reset (two setup/hold checks fire during reset, the first at 2.76 ns) |

# 4. Performance Evaluation

## 4.1 Final result

| Metric | Value |
|---|---|
| Declared clock period | 1.600 ns |
| PAT2 / PAT5 cycles | 42,894 / 47,132 (sum 90,026) |
| Total time (PAT2 + PAT5) | 144,041.6 ns |
| Die area | 2,677,466.878 µm² |
| **AT** | **3.85667 × 10¹¹ ns·µm²** |

PAT0 takes 18,464 cycles. The PAT2 + PAT5 total of 90,026 cycles is about 4% above twice the 43,200-cycle per-pattern lower bound of Section 1.2. It can come this close because the left and right skips remove read cycles that the bound counts as necessary.

## 4.2 History

| Version | Period (ns) | PAT2 + PAT5 | AT | Change |
|---|---|---|---|---|
| v20 (withdrawn) | 1.560 | 91,155 | 3.81799e11 | Analysed with SI off and custom path groups; withdrawn as non-compliant |
| v20.1 | 1.780 | 91,155 | 4.35642e11 | Same database, SI-aware flow, path groups removed |
| v20.2 | 1.720 | 91,155 | 4.20957e11 | Data-path buffer ECO |
| v21 | 1.720 | 90,026 | 4.15744e11 | New RTL a14c (−1,129 cycles) |
| v21.1 | 1.680 | 90,026 | 4.06075e11 | Buffer and reroute ECO |
| v22 | 1.620 | 90,026 | 3.91572e11 | a14c placed and routed with the SI-aware flow from the start |
| v22.1 | 1.600 | 90,026 | 3.86738e11 | Post-route data ECO |
| **v23 / v23.1** | **1.600** | **90,026** | **3.85667e11** | 97 rows (one fewer) + post-route data and clock ECO; v23.1 adds 20 one-step downsizes of non-critical cells for more timing margin |

Area is the same for every row up to v22.1; v23 uses 97 rows (−7,439.7 µm², −0.28%). Under the compliant SI-aware flow, AT improved by 11.5% from v20.1 to v23. The first −6.8% came from the new RTL and buffer ECOs (v20.1 → v21.1). The remaining −5.0% came from implementing that RTL with the SI-aware flow from placement onwards, from the final ECOs and from one fewer standard-cell row (v21.1 → v23).

## 4.3 Limits

On the final database the period is limited by register-to-register logic, not by the SRAM read itself. Re-timed at 1.580 ns with the same SI-aware analysis used to close 1.600 ns (zero uncertainty, propagated clocks), 242 register-to-register endpoints fail, the worst by 23 ps and 84 of them by more than 10 ps. The worst path is the 12-cell DP compare from an s1 candidate register to a `winbase` register, and its capture clock arrives 108 ps before its launch clock. The SRAM read paths still pass by 5 ps: the macro clock-to-Q delay for a falling output is 1.486 ns and the capturing flip-flop needs [lib value] ps of setup. The SRAM address inputs fail by 2 ps. The SRAM clock low pulse is 0.895 ns, above the 0.887 ns minimum, so the duty cycle does not cap 1.580 ns. During the 1.600 ns ECO, each sizing step moved other endpoints by 3–10 ps after rerouting, which is why the long tail of endpoints near zero slack could not be closed. Area is dominated by the 28 macros (54.9% of the die), which the image size fixes for a 24-byte-per-cycle design.
