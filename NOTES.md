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
