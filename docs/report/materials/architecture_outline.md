# v22.1 architecture and optimizations: factual outline (not report prose)

RTL: `01_RTL/SCE.v` of v22.1 (5,035 lines, sha256 `f0022377…`, ledger name "a14c"). All line numbers below are in that file; a copy is in the v22.1 tar and at host2 `/var/tmp/o1audit.P6y2/x/team055_final/01_RTL/SCE.v`. Design history and early measurements: `NOTES.md` (repo root). Only blocks enabled by the `` `define `` list at SCE.v:1–83 count. `CYC_C6D` is *not* defined, so its 21 regions are inactive.

## 1. Algorithm mapping (what the hardware computes)
- Seam carving: one DP pass per seam, argmin over the bottom row, then a 1-row-per-cycle backtrace. Header comment SCE.v:83–98; states `S_IN … S_PRE` SCE.v:121.
- **Lazy compaction**: up to NL = 4 removed seams stay *pending* per row instead of being written back. The read path skips them on the fly with per-row thresholds (out[O] = stored[O + #{t ≤ O}]), and a write-back pass happens every 4th seam. NOTES.md:86; NL at SCE.v:114; thresholds SCE.v:432–447; stationary threshold planes (SCE339) SCE.v:376.
- Column 0 wrap handling (|R−L| = 0 trick, `cz` added later): SCE.v:92–94.

## 2. Memory organisation (28 × sram_1024x8_t13, no other macro)
- Image: 24 banks, column j → bank j % 24, address row·8 + j/24. SCE.v:84, instances `G_IMG` SCE.v:856–880. Gives 24 B/cycle for the DP.
- Back pointers: 4 banks `G_PTR` SCE.v:1325–1345, base-3 packing (3 trits per 5 bits; trit decode SCE.v:978). Two rows are decoded per backtrace read (SCE.v:85–86). Write: one quarter of a row per macro per chunk (SCE.v:887). Note: the header comment at SCE.v:85 still says "5 banks"; the design has 4.
- Overflow bits of the quarter code (`orec`) are stored in image banks 20..23 of chunk 7: SCE.v:233–238, 758, 800–806.
- Floorplan: 4 macro rows × 7 columns with two standard-cell channels (see `full_chip_placement.png`). Gap of 0.6 µm or more between SRAM GDS (COOL Q25).

## 3. Datapath and control
- Elastic DP pipeline q0 → qa → s1..s3, advancing only on a fire (SCE347 fl3). SCE.v:301–303, pipeline description SCE.v:1356–1359. The M line holds 24 entries of 15-bit costs (`ML`, SCE.v:291–293).
- Slot schedule per row (reads, write-back of row i−1, per-slot constants in A/B/C stages): SCE.v:396–417.
- Backtrace: 4 stages (pins / SRAM Q / pqr composite / decode) SCE.v:888–1009. Argmin drain `DN = 9` SCE.v:193–194.
- Output gearbox / paced S_OUT: SCE.v:97, 177.

## 4. Cycle-reduction features (all enabled in v22.1)

| Feature | What it does | RTL (enabled `ifdef` regions) | Measured effect / ledger |
|---|---|---|---|
| LSK (left-skip), `LSK_CUTA/CUTB/HL4/V3/TQ/WRP` | In passes whose new seam stays right of column 98, skip chunks 0..2 (cols 0..71) using a checkpoint. `LSK_WRP` extends it to write-back passes. | Comment SCE.v:296; LSK_WRP 16 regions (297–299 … 4367–4369); LSK_TQ 8 (346–361 … 4634–4636); LSK_CUTA 3350–3367, 3571–3582; CUTB 3374–3380; HL4 3562–3566; V3 3572–3579 | LSK_WRP −768 cycles (ledger 1835); left-skip bug root cause and fix (ledger 1838, 1983) |
| C6 (`LSK_C6`, SCE345) | A second left-skip regime at stored widths 164/160 (passes 25–27, 29–31). A skip row reads chunks 1..6; the checkpoint {M(i,47), dir, overflow} is kept in unused pointer-macro words. | Comment SCE.v:322–328; 20 regions 322–344 … 4548–4556; PTR address mux 1260–1273, 1279–1288; guard 1313–1315 | Model −889 cycles (ledger 2509); "C6 passes" (ledger 9114) |
| R-Skip (`RSK`, plus `R_INP`) | Mirror of LSK on the right side: the write-back pass seeds stored column 72, and the prefix moves left one lane per pending seam. R and L seed/consume in disjoint passes and share four image banks. | Comment SCE.v:268–281; 80 regions spanning SCE.v:2–4881 (first 2–4, 268–291; last 4877–4881; bulk in 309–1203, 1380–2482); R_INP 2287–2303, 2599–2612 | R-Skip track ledger 9900–10137; first MET RTL a08: PAT2+5 −1,375 (−1.51%) (10124); area problem then fix (10129, 10155) |
| a14c timing cuts | a13 → a14 (pqDU2, 14 FF→E direct paths, 14 data enables) → a14c (hand-instantiated fixed FFs moved back to behavioral so DC can retime) | defines `R370_*`, `R371_*`, `CYC_*` SCE.v:5–69 | ledger 10175–10219; a14c = −1.24% cycles vs v20 (10307); 91,155 → 90,026 (PAT2+5) |

## 5. Implementation flow (what makes v22.1 compliant)
- **Synthesis**: TA v3 `syn.tcl`; edits only inside lines 46–50: CYCLE 1.90 tighten/restore (A51), `set_dont_retime` (open Q92), a temporary 0.30 uncertainty restored to 0.1, and `set_min_delay` hold fix. DC-inserted ICGs (DC `-gate_clock`, TLATNCA only; RTL `R370_NOICG`). Final DC MET +0.01 / +0.09. Audit: `exp/o1/AUDIT_v22.1.md`.
- **APR SI-on flow** (after v20 was withdrawn for SI off + custom path groups, ledger 10424–10425):
  - `SIAware true`, `setSIMode -setup_slack 3 -hold_slack 3` (COOL A76/A83), applied the same way in DB, STA and SDF.
  - TA SDC with CYCLE 2.90 + `set_propagated_clock` only. No custom path groups remain (A80). SDF written at the final APR CYCLE (A59).
  - Ledger 10433–10486; seeds and stop-loss 10518–10537.
- **Post-route data ECO** (equivalent-cell / buffer, A77/989675). v22 → v22.1 = e6: PTR BUFX16, NAND A/D pin swap, X2→X4, IMG23 Q4/Q5 reroutes, two NAND3X1→X2. Clock nets unchanged (868 CK nets, 11,205 clock instances). Ledger 10483–10486; checklist `exp/a1/si/eco8710/e6/seal1600/CHECKLIST_1600.md`.
- **Period floor**: 1.580 fails on SRAM Q↓ (~1.49 ns) + capture setup ([lib value]–[lib value] ps). Capture-skew CTS (+15/+25 ps) breaks other paths. Ledger 10487, 10517–10518.

## 6. Figures and tables available in this folder
`full_chip.png`, `full_chip_placement.png`, `sram_zoom.png`, `drc_lvs.md`, `performance.md`/`.csv`.
