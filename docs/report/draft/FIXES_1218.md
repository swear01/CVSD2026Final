# Report draft fixes, 2026-12-18

Draft: team055_report.md (sections 1-2, 4 checked against RTL). Source of truth: 01_RTL/SCE.v of the v23.1 submission tar (5035 lines). SCE.v and all submission files are unchanged; its stale header comments (lines 5, 106: "5 banks", "base-3") stay as sealed.

| # | Item | Before | After | RTL evidence (SCE.v) |
|---|---|---|---|---|
| 1 | Back pointers (2.1) | Base-3, 3 trits in 5 bits, one read = 2 rows | Quarter checkerboard: 3 lane pairs x 3 bits = 9 bits per quarter (8 in macro, 1 overflow bit in image bank 20+M); one read = 4 rows | Comment lines 880-892 (layout, "four rows of group g"); `pk` 12 lane-pair codes, 9 bits per quarter, line 1168; overflow in bank 20+M at {g,j,7} bit k |
| 2 | Pointer SRAM count | 5 banks (header comments) / ambiguous | 4 pointer macros (28 = 24 image + 4 pointer) | `G_PTR` loop g = 0..3, line 1325 |
| 3 | M line (2.2) | 24 flip-flop entries of 15 bits per chunk | ML (entry 0) + 3 FL stages, 24 lanes x 15 bits, shifted on push; fixed tap nC-5 | `g_ML` (12 x 2 lanes) / `g_FL` (3 x 24), lines 3957-3971; tap lines 302, 1447-1449, 3729 |
| 4 | Compare (2.2) | s1 forms sums, later stages compare | s1 registers sU/sL/sR; compare is combinational after s1; registered at s2 into winbase / ltl / ltr; s3 forms pointer codes | Lines 1357, 1520-1548 (ltl/ltr), 4053, 4104 (`winbase <= ...`) |
| 5 | Argmin (2.3) | Three-level tree, 9-cycle drain | Streamed per row-127 chunk leaving s2 (12 pairs, 6 group winners, 3 finalists, running minimum, leftmost on ties), 9-cycle drain | Comment line 1555-1560; `DN = 4'd9` line 194; `dn` counter lines 1858-1860 |
| 6 | Backtrace (2.3) | One pointer read advances 2 rows; trit decode | One read decodes a 4-row group; composite stage resolves the 4-row chain per 6 start lanes; lane decode; quarter exit re-reads the group | Comment lines 884-889; `cS3L..cS0R`, `cB0`, `cTe` lines ~895-905; `stp0..stp3` lines 1155-1170 |
| 7 | ICG (2.4) | Described DC -gate_clock vs "RTL latches" only | `R370_NOICG` defined: RTL has no hand-instantiated ICG, all gating inserted by DC `-gate_clock` | `` `define R370_NOICG`` line 8; each `TLATNCAX12` instance sits in the unused `else` branch (e.g. lines 2815, 3959, 3965) |

Other changes: 2.1 overflow-bit row reworded to match the bank 20+M / word 7 / bit k placement (same evidence as #1). No other mismatch found in sections 1-4 (28 macros, DN = 9, pipeline q0/qa/s1/s2/s3, NL/R-Skip structure checked against the RTL; cycle and timing numbers are from run records, not re-derived from SCE.v).

PDF regenerated: md2tex.py then pdflatex twice; 7 pages.
