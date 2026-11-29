# Submission status, 2026-11-30 (SCE303)

The candidate is RTL `origin/codex-sce294-cand` @ `2ae2ccd627184ea532d8ed4bfbd483cf94781486`. Synthesis is SCE290 (DC at 1.780, netlist not out yet). APR is SCE295 (`origin/codex-sce295-apr` @ `54301b4`, `04_APR/n33/`).

| Item | State |
|---|---|
| `01_RTL/SCE.v`, `rtl_sim.f` | Present in 2ae2ccd. Single file. The bottom section of `rtl_sim.f` adds the SRAM model, `-v .../tsmc13_neg.v` and `+nospecify`. Spec p.26 allows design files and define flags there. `+nospecify` is a compile option, not a define: low risk, but it is not literally in the allowed list. |
| `02_SYN/SCE_syn.{area,timing_min,timing_max}` | **Missing.** Waiting on SCE290. Copy from `02_SYN/Report/`. |
| `03_GATE/SCE_syn.v`, `SCE_syn.sdf` | **Missing.** Waiting on SCE290. |
| `03_GATE/gate_sim.f` | **Needs edit.** 2ae2ccd still has the TA copy with the SRAM line commented out. |
| `04_APR/final`, `final.dat` | **Missing.** The `n33.tcl` flow saves only `DBS/place\|cts\|route`. A `saveDesign final` is needed. |
| `04_APR/Report/summaryReport.rpt` | **Missing.** Not in `n33.tcl`. `04_APR/finE.tcl` on main-codex has the finishing step. |
| `04_APR/Report/SCE_postRoute{,_hold}.summary` | **Missing.** `n33.tcl` uses `-prefix N33` and writes to `reports/`. Re-run with `-prefix SCE_postRoute` after filler. |
| `04_APR/Report/SCE.geom.rpt`, `SCE.conn.rpt`, `SCE.antenna.rpt` | **Missing.** `n33.tcl` writes `route.drc`, plus `route.conn` with `-noAntenna`, and has no `verifyProcessAntenna`. |
| `04_APR/SCE.gds` | **Missing.** `n33.tcl` has no `streamOut` and no `addFiller`. Core filler is required (p.29). |
| `05_POST/SCE_pr.v`, `SCE_pr.sdf` | **Missing.** `n33.tcl` has no `saveNetlist` / `write_sdf`. Use `saveNetlist -excludeCellInst {FILL64 FILL32 FILL16 FILL8 FILL4 FILL2 FILL1 ANTENNA}` and `write_sdf -max_view av_max -min_view av_min`, as in `04_APR/finE.tcl`. |
| `05_POST/post_sim.f` | **Needs edit.** Uncomment the SRAM line. |
| `reports/design.spec` | **Stale.** 2ae2ccd has periods 1.80 and RTL/GATE total 178097.4 ns from an older design, and team number `team000`. Fill in 1.780 and the measured PAT2+PAT5 totals, APR area, DRC and LVS. |
| `reports/teamID_report.pdf` (COOL only) | **Missing.** |
| `04_APR/*.rpt` on main-codex | These are for an older deliverable (11-24, R18s). Do not submit them with the new netlist. |

The `04_APR/finE.tcl` steps run in this order: filler, `timeDesign`, `summaryReport`, `verify_drc`, `verifyConnectivity -type all`, `verifyProcessAntenna`, `saveNetlist`, `write_sdf`, `streamOut`. They map one-to-one onto the missing APR items. Only the output names, the `Report/` directory and `saveDesign final` need to change.
