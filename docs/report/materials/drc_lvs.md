# v22.1 DRC / LVS / physical verification summary

Design: tag v22.1, tar `team055_final_8710_1600.tar.gz` sha256 `3f0af8cd…`, 98 rows, die 2016.18 × 1331.68 µm.

## Signoff (IC Validator, standalone, on the shipped GDS + SCE_pr.v)

ICV inputs match the shipped files (`exp/a1/si/eco8710/e6/seal1600/phy/inputs.sha256`).

| Check | Tool / deck | Result | Source |
|---|---|---|---|
| DRC | ICV Y-2026.03-SP1, `ICV13S_8M.drc.rs` | **CLEAN**: 0 rules violated, 0 violations | `icv_drc_summary.txt` (copy of `phy/drc/drc_summary.txt`); `phy/drc/drc_results.txt:57-63` |
| LVS, top level | ICV `ICV_LVS.rs`, SRAM as black box | 65,968 instances / 52,624 nets / 79 ports matched; **0** unmatched instances, nets or ports | `phy.log`; `icv_lvs_errors_head.txt` |
| LVS, raw verdict | same | **FAIL**, only on the SRAM black box: `SRAM_1024X8_T13 != SRAM_1024X8_T13`, 31 unmatched schematic / 90 unmatched layout black-box ports | `icv_lvs_errors_head.txt:40-80` |
| LVS, SRAM classification | project script | PASS: 28/28 macros, 812/812 unique live SRAM signal connections, 586 SRAM-touching nets partition-identical between DEF and ICV, 56/56 PG checks | `phy/classify.txt` |
| LVS, other rule hits | same run | `text_open_rename` 31 (the SRAM port texts above); `text_short_path` VDD↔`VDD:` and VSS↔`VSS:` 1 each (two labels for the same supply net); `Text Shorted` 2 | `icv_lvs_results_excerpt.txt` (results.txt:72-83), `phy/lvs/layout_errors.txt:24-27,99-114` |

How to read it: the SRAM is a black box (no transistor view), so ICV reports its ports as unmatched. The design-level compare is clean. The project and TA treat this as the accepted SRAM-only mismatch (ledger 9458, 9511).

## In-tool (Innovus 25.10, restored final DB)

| Check | Result | Shipped report | Re-run by O1 |
|---|---|---|---|
| verify_drc | No DRC violations | `04_APR/Report/SCE.geom.rpt` | `/var/tmp/o1audit.P6y2/inn/out/drc.rpt` |
| verifyConnectivity | Found no problems or warnings | `04_APR/Report/SCE.conn.rpt` | `…/inn/out/conn.rpt` |
| verifyProcessAntenna | No violations found | `04_APR/Report/SCE.antenna.rpt` | `…/inn/out/ant.rpt` |
| checkPlace | clean | — | `…/inn/out/checkplace.rpt` |
| SRAM GDS overlap (COOL Q25) | 28 macros, 0 overlaps, min gap 0.6 µm | `Report/Q25_nooverlap.rpt` (dropped from the ADFP repack) | `exp/o1/AUDIT_v22.1.md` |

## Timing / equivalence (for the same report section)

| Item | Result | Source |
|---|---|---|
| Post-route STA at APR CYCLE 2.90 (SI-aware, setSIMode 3/3) | setup WNS +0.207 ns, hold WNS +0.009 ns, 0 violations | `exp/o1/AUDIT_v22.1.md` |
| DC (CYCLE 1.90 tighten/restore) | setup MET +0.01, hold MET +0.09 | `02_SYN/SCE_syn.timing_max/min` |
| LEC (Formality 2026.03) SCE_syn.v vs SCE_pr.v, SRAM black box | SUCCEEDED: 10,932 passing / 0 failing / 0 aborted | `exp/o1/AUDIT_v22.1.md` §D |
| Post-sim at exactly 1.600 ns, TA v3 TB, 1 ps | PAT0/2/5 PASS, 0 timing-check violations, SDF IOPATH 100%, TCHK 99.95% | `exp/o1/AUDIT_v22.1.md` |
