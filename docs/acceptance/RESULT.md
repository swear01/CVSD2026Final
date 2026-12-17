# v23.1 final acceptance: RESULT (O1, 2026-12-18)

- **Package:** `team055_final_v23.1_1600.tar.gz`, sha256 `ee4508ec…c39b` (Release v23.1, main 3818bacb), extracted fresh to host4 `/var/tmp/o1final.qLqL`. Only tar files were used.
- **Repo:** base commit `44681a35`; this file is in the O1 commit that adds `docs/acceptance/`. Times are +08 on 12/18.
- **Details:** rule review in REVIEW.md, evidence in `ev/`.

**Overall: PASS. 0 FAIL. 2 pre-submission TODOs (tar names, report PDF).**

## Gate reruns from the tar
| # | Item | Result | Evidence | Time |
|---|---|---|---|---|
| 1 | Tar sha + manifest | PASS: sha OK, 67/67 manifest lines match, 0 symlinks | `ev/TAR.sha256` | 01:54 |
| 2 | STA @ APR CYCLE 2.90, SI on + A76, restored from tar DB | PASS: SI 3/3, period 2.900; setup +0.363 / TNS 0 / 0 viol, hold +0.005 / 0 / 0; equal to tar Report; groups = defaults only | `ev/restore.log`, `ev/restore/` | 01:57 |
| 3 | SDF from the tar | PASS: regenerated SDF identical apart from DATE and order (105,844 arcs); SCE_pr.v identical | `ev/restore.log` | 01:57 |
| 4 | Post-sim 1 ps exact 1.600: PAT0/2/5/7-proxy | PASS 4/4: 18464/42894/47132/50789 = golden; tchk after cycle 10 = 0 (2 reset-time R_219 at 2.763 ns); C14 known-CK 224/224, reads 224/224; SDF = tar | `ev/pat*.log`, `ev/sim/pat*/` | 01:57–02:01 |
| 5 | Post-sim, TA TB (10 ps, PERIOD 1.600 only) PAT0-5 | PASS 6/6, same cycles; 2 tchk at 2.763/2.809 ns (reset, before cycle 2; SPEC p.27 ignores first 10 cycles) | `ev/tasim_post.log` | 02:05 |
| 6 | Gate sim, TA TB at 2.60 with tar SCE_syn.sdf, PAT0-5 | PASS 6/6, tchk 0, cycles = golden | `ev/tasim_gate.log` | 02:01 |
| 7 | RTL sim, TA TB at 10.0, PAT0-5 | PASS 6/6, cycles = golden | `ev/tasim_rtl.log` | 01:58 |
| 8 | SRAM Q arc ≤ period − 0.010 (1.590) | PASS: max 1.556 (G_PTR_1 Q[7]) | `ev/phy/qarc.txt` | 01:57 |
| 9 | ICV DRC (tar GDS) | PASS: RESULTS CLEAN, 0 nonzero rules, M1.S.3 0 | `ev/phy/drc/` | 01:58 |
| 10 | ICV LVS (tar GDS vs PG netlist regenerated from the tar DB) | PASS: SRAM-only mismatch (31/83 black-box ports); top mismatches 0; 64,358 inst / 52,488 nets / 79 ports; 28/28 macros, 812/812 signals | `ev/phy/lvs/`, `ev/phy/classify.txt` | 01:58 |
| 11 | Q25 SRAM no-overlap | PASS: 28 SREF, 0 overlap pairs, min gap 0.6 µm (two parsers) | `ev/phy/q25.txt`, `ev/phy/nooverlap.txt` | 01:58 |
| 12 | Custom path groups | PASS: 0 (restored/timing/sdf audit, A80) | `ev/restore/*.groups` | 01:57 |
| 13 | Preflight (QN / empty modules / X-loop) | PASS: modules 75 empty 0; QN none missing; xnx TOTAL 1 (U23733, known), SELFLOOP 0 | `ev/phy/pre*` | 01:57 |
| 14 | Formality LEC SCE_syn.v ↔ SCE_pr.v | PASS: SUCCEEDED, 10,932 passing / 0 failing / 0 aborted / 0 unverified | `ev/lec/` | 02:00 |
| 15 | design.spec matches the tar and the reruns | PASS: 90,026 cycles × 10.0 / 2.60 / 1.600 = spec times; area 2,677,466.878 = summaryReport Core = Chip = DEF | REVIEW F5 | — |
| 16 | AT | Public PAT2+PAT5: 1.600 × 90,026 × 2,677,466.8782 = **3.85667e11**. SPEC p.36 grades PAT2+PAT5+PAT7 (PAT7 hidden); proxy PAT7 50,789 gives about 6.0324e11 (indicative) | REVIEW T1-T2 | — |

## MAIN's 10 RULECHK open items
| # | Item | Verdict | Evidence (detail in REVIEW §E) |
|---|---|---|---|
| (1) | Tar naming | **TODO** | Rename to `cvsd_hw_team055_final_v<k>.tar.gz` (ADFP, /path/to/share/home/<first member>/) and `team055_final_v<k>.tar.gz` (COOL), k an integer; top dir `team055_final/` already correct |
| (2) | team055_report.pdf missing | **TODO** | COOL tar = this tar's 01_RTL + reports/design.spec (byte-identical) + reports/team055_report.pdf |
| (3) | 90026 cycles / sims reproduced | PASS | Rows 4-7: PAT2 42894 + PAT5 47132 |
| (4) | SDC/syn/TB changes CYCLE only | PASS | TA v3 SCE_dc.sdc vs shipped SDC: CYCLE 2.90 plus allowed post-CTS removals; TB sha 28435f2a, PERIOD only; 03_GATE netlist md5 d7c25fde = DC output, RTL sha f0022377 = tar |
| (5) | inn.cmd `set_clock_uncertainty 0` | PASS (A58) | From `g2per 1.600` (period 1.600 with unc 0: stricter setup; unc removal allowed by A58, （原文略，見課程討論區 #992226）); SCE_apr.sdc restored before every save; final SDC 2.900 / unc 0.1 |
| (6) | No hand edit of synthesized netlist | PASS | SCE_syn.v = DC output byte-identical; ECO only via Innovus eco* commands; LEC 10,932/0; LVS top 0 |
| (7) | SRAM LEF 287.51×241.93 | PASS | Shipped vclef eceaf71e = TA 1151_final_v3 byte-identical; the +8/+8 and 287.51 come from TA v3 itself (v1/v2 b2e95315 = 271.51) per Q21 |
| (8) | SI on / A76 | PASS | SCE.mode SIAware true, setSIMode 3/3; restore reads back si=true 3/3 |
| (9) | CYCLE/sim ratio 1.81 | PASS (residual interpretation risk) | STA ≥ 0 at 2.90, sims at 1.600 with that SDF; Q22/987657/989248/989250/A59 |
| (10) | RTL $display/$fatal/RSK | PASS | Debug macros (SCE_DBG, A14_CHECK, …) not defined; L955 $display sim-only, ignored by DC, never printed; RSK is a design macro, same in RTL sim and DC |

## ADFP 1-cycle gap (MAIN 12/18): ADFP PAT0/2/5 = 18463/42893/47131 vs ours 18464/42894/47132
- **(a) Environment.**
  - VCS: ours is Y-2026.03 (`vcs.sh cur`, host4); ADFP is W-2024.09-SP2.
  - tsmc13_neg.v: ours is sha256 328036ac… (/path/to/cell_library).
  - SRAM model: sram_1024x8_t13.v is sha 02a04a40 in all three TA kits and in ours.
  - **Testbench:** this is the difference. The kit ADFP used (`docs/materials/1151_final.tar.gz` = v1) has testbench.sv sha **58e368a8**. TA v2/v3 (`1151_final_v2/_v3.tar.gz`) and all of our runs use **28435f2a**. v3 adds `` `define I_DELAY 1 `` and three `#(`I_DELAY)` input delays; this is the TA's posedge-race fix, Q4 #981740 (`ev/tb_v1_vs_v3.diff`).
- **(b) Local rerun.** Kit-v1 testbench, kit SRAM model (same sha), PERIOD sed'ed to 1.600 (10 ps timescale), tar's SCE_pr.v/.sdf, PAT0. Result: **PASS, Sim. Cycle 18463**, Total 29540.80 ns, 1 tchk R_25 $setuphold at 2.731 ns (reset). This reproduces ADFP exactly (`ev/post_v1tb_PAT0.log`, host4 `/var/tmp/o1final.qLqL/tasim/postv1`, 12/18).
- **(c) Conclusion.**
  - The gap is a testbench-version convention, not a design behavior difference. The v1 testbench drives inputs with no I_DELAY, so the counter ends one cycle earlier; the function passes under both.
  - The tool version is not the cause: our Y-2026.03 reproduces 18463 with the v1 testbench.
  - design.spec's 90,026 was measured with the current TA testbench (v2/v3, 28435f2a; the A52/A63 rulings refer to the first testbench with an input delay of 1 ns), so **keep 90,026**. A grader on the v1 testbench would see 90,024, only lowering AT.
  - Recommendation: put the v3 00_TB on ADFP for any further reruns.
