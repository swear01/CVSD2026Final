> Historical paths (`exp/...`, `legacy_v7/`, `~/.local/state/r1540x/...`) no longer exist in this tree; see tag `archive/pre-cleanup-1218:<old path>`. Moved docs are referenced by their new paths.

# v23.1 final acceptance: rule review (O1, 2026-12-18)

Package: `team055_final_v23.1_1600.tar.gz`, sha256 `ee4508ecb2d8fcf3a8a68f03c4433ace0448c3a1f937207810cc9c485608c39b` (host2 `/var/tmp/main_v231/`, GitHub Release v23.1, main 3818bacb).
Everything below comes from a fresh extraction on host4 `/var/tmp/o1final.qLqL/extract/team055_final`.
- `TAR.sha256` OK.
- The 67 manifest lines match `V23.1_MANIFEST.sha256`.
- No symlinks.

No working DB was used, and no submission file was changed. Run evidence is in `ev/` (paths below are relative to `docs/acceptance/`).

Abbreviations:
- `X/` is the extracted `team055_final/`.
- `SPEC pN` is docs/materials/115-1_final.pdf page N.
- `CMP` is docs/goal/COMPLIANCE_1540.md.
- `M09`/`M11`/`M30` are the memory files project-sce-cool-rulings-1209/1211/1130.
- `CD:id` is ~/.local/state/sce-cool-draft/cool_544882_after1202.md.
- `L:n` is line n of our working log, which is not in this repository.
- `RC#n` is docs/goal/RULECHK_v231.md row n.

## A. Submission format (SPEC p.30-35)
| # | Rule | Source | Evidence | Verdict |
|---|---|---|---|---|
| F1 | ADFP tree: 01_RTL{SCE.v,rtl_sim.f} 02_SYN{area,timing_min,timing_max} 03_GATE{SCE_syn.v,.sdf,gate_sim.f} 04_APR{final,final.dat,Report/6 rpts,SCE.gds} 05_POST{SCE_pr.v,.sdf,post_sim.f} reports/design.spec | SPEC p.30-31 | `find X` (67 files): every required file is present. Extra: `04_APR/Report/Q25_nooverlap.rpt` | PASS (extra file harmless; dropping it before upload makes the tree match exactly) |
| F2 | Tar name `cvsd_hw_team055_final_vk.tar.gz` (ADFP, in /path/to/share/home/<first member>/) and `team055_final_vk.tar.gz` (COOL); k = version number | SPEC p.32-33, p.35 (5-pt deduction on name/hierarchy/missing file) | The current name `team055_final_v23.1_1600.tar.gz` is an internal release name; its top dir `team055_final/` is correct | **TODO before submission** (= RC#3): repack with `tar -zcvf cvsd_hw_team055_final_v<k>.tar.gz team055_final/` (ADFP) and `tar -zcvf team055_final_v<k>.tar.gz team055_final/` (COOL), k an integer (next unused upload number) |
| F3 | COOL tar = 01_RTL{SCE.v,rtl_sim.f} + reports{design.spec, team055_report.pdf}; contents identical to ADFP | SPEC p.33 | `X/reports/` has only design.spec; the report is not in the package | **TODO before submission** (= RC#4): add `reports/team055_report.pdf` (English, single column, 4 sections, SPEC p.34) to the COOL tar; take 01_RTL and design.spec byte-identical from this tar |
| F4 | Only the bottom section of *_sim.f may be edited | SPEC p.26 | `diff` against TA v3 templates: gate_sim.f and post_sim.f only uncomment the 1K SRAM line. rtl_sim.f also uncomments the SRAM and adds `-v .../tsmc13_neg.v` with a comment; all edits are below the "Can Only Modify" marker. simulate.sh `cmp` confirms post_sim.f equals the TA file plus the SRAM line | PASS |
| F5 | design.spec fields | SPEC p.36; A52/A63 (M09); template header "(PAT2, PAT5)" | `X/reports/design.spec` gives RTL 10.0 / 900260.00, GATE 2.60 / 234067.60, POST 1.600 / 144041.60, area 2677466.878, DRC 0, LVS pass. All three times equal 90026 cycles (42894 + 47132), matching the rerun sims (section B). Area equals `summaryReport.rpt:4312-4313` Core = Chip 2677466.878 = DEF DIEAREA 4032360 × 2655980 / 2000² | PASS |
| F6 | Report content (algorithm, HW, APR screenshot + DRC/LVS, performance) | SPEC p.34 | Draft is `docs/report/draft/team055_report.pdf` (6 pages) | TODO (see F3; not part of this tar) |
| F7 | Deadline 2026/12/22 13:59:59 +08 | SPEC p.35 | — | open (upload step) |

## B. AT and which patterns count
| # | Rule | Source | Evidence | Verdict |
|---|---|---|---|---|
| T1 | Performance = Area × Time; Area = die area; Time = total sim time of the 32-seam runs **PAT2, PAT5, PAT7** (PAT7 hidden, IMG02) | SPEC p.36 (Grading Policy 1/3) | design.spec's template header says "(PAT2, PAT5)" because PAT7 is hidden, so the spec fields can only cover PAT2 + PAT5 = 90,026 cycles | PASS (stated) |
| T2 | Public AT = 1.600 × 90,026 × 2,677,466.8782 | design.spec | = **3.85667e11** (385,666,613,082.93). The graded AT will be 1.600 × (90,026 + PAT7 cycles) × area. With the internal PAT7 proxy (Ap0lr_32, 50,789 cycles) that is about 6.0324e11 (indicative only; real IMG02 is unknown) | PASS |
| T3 | ≤ 2,500,000 cycles per pattern | SPEC p.27 | Largest is 50,789 (PAT7 proxy); public PAT0-5 18,464 to 47,132 | PASS |

## C. TA / COOL rulings (CMP table plus later rulings)
| # | Rule | Source | Evidence | Verdict |
|---|---|---|---|---|
| R1 | Q19: no update_io_latency; propagated clock after CTS | M30; CMP 1.1 | Shipped SDC `X/04_APR/final.dat/mmmc/modes/func_mode/func_mode.sdc` banned-command grep = 0; inn.cmd only has `set_ccopt_property update_io_latency false` (RC#11); SDC line 10 `set_propagated_clock` | PASS |
| R2 | APR SDC = TA SDC with CYCLE changed only; post-CTS removal of set_ideal_network / set_clock_latency allowed | Q18/Q19, 988518 | TA v3 `02_SYN/SCE_dc.sdc` against shipped func_mode.sdc: create_clock 2.900 (L9), uncertainty 0.1 (L242), I/O delay 1 (42 in / 34 out), set_load 1, set_drive 1, max_fanout 20. Removed: ideal_network and latency 0.5 (allowed post-CTS); DC-only commands are not stored. latency.sdc av_max/av_min are 0 bytes | PASS |
| R3 | 988518: hand-written set_clock_latency banned | CD:988518 | Final SDC/latency 0 hits; inn.cmd has only `reset_clock_latency -source … -clock i_clk` (L5118 …), which removes latency | PASS |
| R4 | Q21: no set_ideal_network | M30:10 | Final SDC 0 hits (RC#10) | PASS |
| R5 | A57: never relax/ignore a constraint, even temporarily; A58: the 0.1 uncertainty may be removed in APR | M09 (12/09, posts #992226 (A58) and #992224 (A57), our summary: the TAs let us drop the clock uncertainty in APR, and do not let us relax any other constraint, not even for a while); M11 A65 (post #993690), our summary: that ban is about loosening the original constraints | See item (5) in section E | PASS (A58 removal plus a stricter temporary period) |
| R6 | A59: SDF written at the final CYCLE | M09 | Restore from the tar (`ev/restore.log`): SI 3/3 at period 2.900 for timing and SDF. Regenerated SDF identical to `X/05_POST/SCE_pr.sdf` apart from DATE and order (105,844 arcs) | PASS |
| R7 | A64/A66: no set_multicycle_path (even temporary); no false_path | M09, M11 | Final SDC 0 hits; `grep -ciE 'multicycle|false_path'` on the tar's inn.cmd = 0 (RC#13) | PASS |
| R8 | A65 / 991015 / path-group ruling / A80: no custom path groups left at final timing/SDF | M11; L:10422-10425 | Restore `A2 GROUPS restored/timing/sdf names=clock_gating_default async_default i_clk i_clk default`; `audit_groups … 1` (errors on any residual reg2reg/r2o/ICGE/SRAMQ_L/WINB) passed; `ev/restore/*.groups` | PASS |
| R9 | A70 / A76 / A83: SI on for final STA/SDF; setSIMode setup/hold slack reselect (3.0) | L:10437-10450; memory project-sce-si-on-a76 | `X/04_APR/final.dat/SCE.mode:55` `setDelayCalMode -SIAware true`, `:66-67` `setSIMode -hold_slack 3 / -setup_slack 3`; restore log `si=true coupled=true setup=3 hold=3`, "Signoff Settings: SI On" ×3 | PASS (= RC#26; COOL text is in L/memory, not verbatim) |
| R10 | A81-2 / MAIN ruling: TA gate = STA meets at APR CYCLE 2.90 (SI on + A76) plus sims at the declared period | L:10450 | Restored STA setup WNS +0.363 / TNS 0 / 0 viol; hold +0.005 / 0 / 0; equals `X/04_APR/Report/*.summary` | PASS |
| R11 | Q22 / 987657 / 989248 / 989250 / A38-2: synthesis, APR and sim periods are independent; grading uses the design.spec period; STA must pass at the SDC CYCLE | CD:987657, 989248, 989250, 988533 | DC 1.90 MET; APR 2.90 STA ≥ 0 (R10); sims at 1.600 pass (section D). The ratio 2.90/1.600 = 1.81 is larger than the TA examples | PASS (= RC#27; residual interpretation risk unchanged since v13, accepted by user per CMP U-07) |
| R12 | A54: sim period a multiple of 0.02 | M09 | 1.600 = 80 × 0.02; TB 10 ps timescale run exact (section D, post-TA) | PASS |
| R13 | A67-1/2: check_edge SDF all annotated; SRAM min_period from worst lib | M11 | Sims `sdf_err 0`; SRAM PERIOD/WIDTH/SETUPHOLD annotated (RC#29) | PASS |
| R14 | Q25: SRAM GDS must not overlap | M30/Q25 memory | `ev/phy/q25.txt` (own GDS SREF parser): n 28, overlap_pairs 0, min_gap 0.6 µm; `ev/phy/nooverlap.txt` (kit nooverlap.py on the tar GDS): NOOVERLAP PASS, 28 instances, 0 pairs | PASS |
| R15 | Q9 / Q16-ii / Q21: 1K SRAM LEF from TA v3, unmodified | T:10, M30:10 | See item (7) in section E: byte-identical to TA v3 | PASS |
| R16 | Q20 / Q31: no latch storage; TLATNCA ICG allowed (Q2) | M30, CD:987231 | `X/05_POST/SCE_pr.v`: TLAT* = 74, all TLATNCAX2-8 (ICG); LAT* = 0, DFFN* = 0. Formality: LAT compare points 0 (`ev/lec/status.rpt`). RC#16: every ECK drives only FF CK | PASS |
| R17 | 989258: no parallel std-cell outputs | CD:989258 | ICV LVS 0 unmatched top nets/instances (a merged-output short would show up); ICV DRC clean; RC#17 0 multi-driver nets | PASS |
| R18 | 989258 / 989675 / 991025: no hand edit of the synthesized netlist; Innovus ECO OK | CD | See item (6) in section E | PASS |
| R19 | dont_use RF*/RFRD*/TIEHI/TIELO; constants by tie insertion | T:14 | SCE_pr.v RF* 0, RFRD* 0; TIEHI 50 / TIELO 43 from addTieHiLo (syn netlist 0) (RC#20) | PASS |
| R20 | 987659: ANTENNA may be excluded from the netlist | CD | saveNetlist -excludeCellInst ANTENNA; antenna rpt "No Violations Found" | PASS |
| R21 | 988483: SRAM setup/hold in SCE_syn.timing_* | CD | `X/02_SYN/SCE_syn.timing_max/min` from DC (RC#30, MET 10/10) | PASS (carried over from v22.1; 02_SYN unchanged) |
| R22 | S-01: at least one SRAM | SPEC p.23 | 28 sram_1024x8_t13 | PASS |
| R23 | S-07: ring/stripes 2 µm, follow pins, filler, GDS | SPEC p.28-29 | tar `final.dat/inn.cmd`: L65 `addRing … -width 2` (VDD/VSS, M7/M8), L67 `addStripe -nets {VDD VSS} -layer M6 -direction vertical -width 2`, L66 `sroute -connect {corePin blockPin}` (follow pins), L5125 `addFiller FILL64…FILL1`; `X/04_APR/SCE.gds` present; ICV DRC CLEAN on it | PASS |
| R24 | Q92 / Q96 | L:10668 | Still unanswered on COOL; no part of v23.1 depends on them (Q92 dont_retime is a synthesis lever not used here) | n/a (open, no dependency) |
| R25 | 12/02 user: RTL must pass the TA filelist RTL sim | DC memory | Section D RTL PAT0-5 PASS | PASS |

## D. Verification rerun from the tar (details in RESULT.md)
- **STA:** restore of `X/04_APR/final` on host4, Innovus 25.10, at 2.900 with SI on and A76 3/3. Setup +0.363, hold +0.005, 0 violations. The regenerated SDF is identical apart from DATE and order, and SCE_pr.v is identical.
- **Post-sim, 1 ps TB:** PAT0/2/5/7-proxy at 1.600. Cycles are 18464 / 42894 / 47132 / 50789, each equal to golden. tchk after cycle 10 is 0; the only 2 tchk are R_219 $setuphold at 2.763 ns, during reset. C14 known CK 224/224, reads 224/224. The SDF sha matches the tar.
- **Post-sim, TA TB unmodified apart from PERIOD 1.600 (10 ps timescale):** PAT0-5 pass with the same cycles. There are 2 tchk at 2.763 / 2.809 ns (R_219, c6r_reg_0_), both before cycle 2. SPEC p.27 says reset-time violations in the first 10 cycles are ignored.
- **RTL, TA TB at 10.0:** PAT0-5 PASS. **Gate, TA TB at 2.60 with the tar's SCE_syn.sdf:** PAT0-5 PASS, tchk 0.
- **SRAM Q arc:** max 1.556 (G_PTR_1 Q[7]), within the 1.590 limit (period − 0.010).
- **ICV DRC:** CLEAN, M1.S.3 0. **ICV LVS:** raw FAIL on SRAM black-box ports only (31 schematic / 83 layout). The classifier passes: top mismatches 0, 64,358 instances / 52,488 nets / 79 ports matched, 28/28 macros, 812/812 signals.
- **Formality 2026.03, SCE_syn.v ↔ SCE_pr.v (SRAM as black box):** SUCCEEDED, 10,932 passing, 0 failing / aborted / unverified.

## E. MAIN's 10 open RULECHK items
| # | RULECHK row | Question | Evidence | Verdict |
|---|---|---|---|---|
| (1) | RC#3 | Tar naming | SPEC p.32-33. The correct names are `cvsd_hw_team055_final_v<k>.tar.gz` (ADFP, placed in `/path/to/share/home/<first member>/`) and `team055_final_v<k>.tar.gz` (COOL). k is an integer; "v23.1_1600" does not fit the pattern. Top dir `team055_final/` is already correct | **TODO before submission** |
| (2) | RC#4 | team055_report.pdf missing | The COOL tree needs `reports/team055_report.pdf` (SPEC p.33). This tar is the ADFP tree. The report draft is docs/report/draft/team055_report.pdf. Build the COOL tar from this tar's 01_RTL plus design.spec (byte-identical) plus the PDF | **TODO before submission** |
| (3) | RC#7 | Cycles 90026 / sims not reproduced | RTL 10.0, gate 2.60 and post 1.600 PAT0-5 all PASS with the TA TB, plus the 1 ps PAT7 proxy. PAT2 42894 + PAT5 47132 = 90026 = design.spec times / periods. Graded Time also adds PAT7 (hidden) | PASS |
| (4) | RC#9 | SDC/syn.tcl/TB changes CYCLE only | SDC: R2 above (TA SCE_dc.sdc against the shipped SDC, only CYCLE 2.90 plus the allowed post-CTS removals). TB: sims use TA v3 testbench.sv sha 28435f2a with only PERIOD changed (`diff` = 1 line; the 1 ps run also changes the timescale, used only as an extra check). syn.tcl is not shipped; DC provenance: `03_GATE/SCE_syn.v` md5 d7c25fde = host4 `/var/tmp/r1540_w6e_dc_zTea/02_SYN/Netlist/SCE_syn.v`; that run read SCE.v sha f0022377 = tar 01_RTL/SCE.v | PASS (syn.tcl byte-compare outside the tar: v22.1 audit `exp/o1/AUDIT_v22.1.md`; 02_SYN/03_GATE unchanged since v22.1) |
| (5) | RC#15 | `set_clock_uncertainty 0` in inn.cmd (~5197/8597/11004/15298/…): A57 or A58? | Each line is inside proc `g2per` (`exp/o3/a14cdraw/sion/lib.tcl:11-15`), called as `g2per 1.600` by the ECO scripts (`exp/o2/rows/eco/eco8*.tcl:16`, O2PER default 1.600). It sets `create_clock -period 1.600` and unc 0 for interactive ECO optimisation. Setup required time 1.600 − 0 is stricter than the original 2.900 − 0.1 (A51/A66: stricter targets OK). The only loosening is unc 0.1 → 0, which A58 explicitly allows in APR. Hold: removing 0.1 is the same A58 removal. Before every save the flow restores `update_constraint_mode -sdc_files SCE_apr.sdc` (inn.cmd L5115, 8546, 10953, 15247, …, last block before final `saveDesign pkg/final`). The final DB SDC has 2.900 and unc 0.1 (func_mode.sdc L9, L242), and final STA/SDF run at those (restore SI log period 2.900) | PASS (A58 + stricter period; no A57 relaxation of an original constraint) |
| (6) | RC#18 | No hand edit of the synthesized netlist | 03_GATE/SCE_syn.v is byte-identical to the DC output (md5 d7c25fde). Post-route changes are Innovus commands logged in `final.dat/inn.cmd` (ecoChangeCell 5206, ecoAddRepeater 52, ecoDeleteRepeater 47, ecoRoute 533 lines; 989675/991025 allowed). Formality SCE_syn.v ↔ SCE_pr.v: 10,932/10,932 passing, 0 failing/aborted (10,310 DFF, 588 BBPin, 34 port). ICV LVS top mismatches 0 | PASS |
| (7) | RC#23 | SRAM LEF 287.51×241.93 vs 271.51×225.93 | `X/04_APR/final.dat/libs/lef/sram_1024x8_t13.vclef` sha256 eceaf71e… is **byte-identical to TA `1151_final_v3.tar.gz`** (~/.local/state/ta-final-v3/, tar sha 226d6458…) `1151_final/sram_1024x8_t13/sram_1024x8_t13.vclef`. docs/materials/1151_final.tar.gz (v1) and 1151_final_v2.tar.gz have the older b2e95315… with SIZE 271.51×225.93. The v1→v3 diff (TA's own change): SIZE 271.51→287.51, 225.93→241.93, every pin RECT +8,+8. So the 8 µm comes from TA v3 itself (Q21 #985768, our summary: that release has a corrected SRAM LEF). GDS, _ant.lef, .v and slow_syn.lib are identical in v1/v2/v3 and in the tar | PASS |
| (8) | RC#26 | SI-on / A76 | R9: SCE.mode SIAware true, setSIMode 3/3; restored run reads them back (si=true coupled=true setup=3 hold=3, "SI On" ×3) | PASS |
| (9) | RC#27 | CYCLE/sim-period ratio 1.81 | R11: rulings allow independent periods and grade by the design.spec period; STA ≥ 0 at 2.90 and sims pass at 1.600 with the 2.90 SDF (A59). Same structure as every seal since v13 | PASS (residual interpretation risk, CMP U-07, user-accepted) |
| (10) | RC#32 | RTL $display/$fatal/`ifdef RSK | Debug tasks are under `ifdef SCE_DBG / A14_CHECK / A14_BT_CHECK / SCE_DBG_CTL / R393_CHK`; none of these macros is `define`d in SCE.v, and rtl_sim.f only defines FSDB. One unguarded `$display` (SCE.v:955, "TINR HAZARD") is sim-only: DC ignores system tasks (dc.log only VER-941/VER-209 warnings for L955). It did not print in any RTL/gate/post run. `RSK` (`define at SCE.v:1) is a **design** feature macro (R-Skip), not debug; it is active identically in RTL sim and in DC (DC flist.sv = `include "../01_RTL/SCE.v"`, no -define). Formality and the equal RTL/gate/post cycle counts confirm the same function | PASS |
