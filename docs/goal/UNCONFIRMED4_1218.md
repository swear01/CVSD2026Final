> Historical paths (`exp/...`, `legacy_v7/`, `~/.local/state/r1540x/...`) no longer exist in this tree; see tag `archive/pre-cleanup-1218:<old path>`. Moved docs are referenced by their new paths.

# 4 unconfirmed items (v23.1, team055) — measured/derived

Date 2026-12-18. Inputs read-only; SCE.v untouched (sha256 f0022377b2524480f01f1ac00190bae8d83705026f93315a324133b720c18d06, same on host4).

## Item 1. Cycle breakdown of PAT2 42,894 + PAT5 47,132 = 90,026 (measured, RTL sim)

**Conclusion.** Measured with a passive `bind` monitor in RTL VCS sim at period 10 (TA testbench sha 28435f2a..., unmodified; `+notimingcheck`, no SDF). Both patterns PASS and print `Sim. Cycle: 42894` / `47132`; the per-phase counts sum exactly to those totals (phase = `st` register of u_SCE, one sample per posedge after reset, same alignment as the TB's cycle_cnt). 42,894 + 47,132 = 90,026.

### Phase table

| phase (st) | PAT2 cycles | PAT5 cycles | note |
|---|---:|---:|---|
| S_IN  (input + DP of seam 0, pass 0) | 6,017 | 6,017 | 188*128/4 = 6,016 words + 1 |
| S_DP  (DP read passes 1..31)         | 29,770 | 33,764 | includes write-back passes (wrp) |
| S_ARG (argmin issue)                  | 32 | 32 | 1 per seam |
| S_DRN (argmin drain)                  | 316 | 316 | 9-10 per seam |
| S_BT  (backtrace)                     | 1,756 | 2,000 | data dependent |
| S_TAIL                                | 2 | 2 | after input pass |
| S_PREP                                | 1 | 1 | before output |
| S_OUT (output)                        | 5,000 | 5,000 | (188-32)*128/4 = 4,992 + 8 |
| S_END / S_PRE / idle                  | 0 | 0 | never visited |
| **total**                             | **42,894** | **47,132** | = TB "Sim. Cycle" |

DP cycles = 127 rows * (chunks read per row) + 5 for a read-only pass (full 8 chunks = 1,021; LSK/RSKIP 5 chunks = 640; C6 6 chunks = 767; 7 chunks = 894). Row 127 is not stored, so read-only passes issue 127 reads per chunk; write-back (wrp) passes show 128 and more cycles for the write.

### DP cycles by pass kind

| | full | LSK | C6 | R-Skip | sum DP |
|---|---|---|---|---|---|
| PAT2 | 18 passes / 20,676 | 9 / 6,026 | 4 / 3,068 | 0 / 0 | 29,770 |
| PAT5 | 21 / 26,983 | 4 / 2,560 | 3 / 2,301 | 3 / 1,920 | 33,764 |

Classification rule used: pass is skipping when `lk`=1; R-Skip if `rs`=1, else C6 if `c6m`=1 else LSK (LSK window w_img 172..184 vs C6 widths <=164 are disjoint, check column `w`). Skipped chunk = chunk with 0 landing reads (`rdv_d && rdk_d==k`) in that DP pass. "w" = w_img (width stored in SRAM at the pass), nR = chunks per row.

### PAT2 pass x skip list (p = seams found so far = pass index; pass 0 = input pass, never skips)
```
pass  w  nR wrp kind  DPcyc | reads/chunk0..7 | skipped chunks | ARG DRN BT
  1  188 8  0  full   1021 | 127 127 127 127 127 127 127 127 | - | 1 10 71
  2  188 8  0  full   1021 | 127 127 127 127 127 127 127 127 | - | 1 10 53
  3  188 8  0  full   1021 | 127 127 127 127 127 127 127 127 | - | 1 10 50
  4  188 8  1  full   1156 | 128 128 128 128 128 128 128 128 | - | 1 10 55
  5  184 8  0  LSK     640 |   0   0   0 127 127 127 127 127 | [0, 1, 2] | 1 10 54
  6  184 8  0  LSK     640 |   0   0   0 127 127 127 127 127 | [0, 1, 2] | 1 10 48
  7  184 8  0  LSK     640 |   0   0   0 127 127 127 127 127 | [0, 1, 2] | 1 10 61
  8  184 8  1  LSK     774 |   0   0   0 128 128 128 128 128 | [0, 1, 2] | 1 10 47
  9  180 8  0  LSK     640 |   0   0   0 127 127 127 127 127 | [0, 1, 2] | 1 10 46
 10  180 8  0  full   1021 | 127 127 127 127 127 127 127 127 | - | 1 10 44
 11  180 8  0  LSK     640 |   0   0   0 127 127 127 127 127 | [0, 1, 2] | 1 10 55
 12  180 8  1  LSK     772 |   0   0   0 128 128 128 128 128 | [0, 1, 2] | 1 10 70
 13  176 8  0  LSK     640 |   0   0   0 127 127 127 127 127 | [0, 1, 2] | 1 10 43
 14  176 8  0  full   1021 | 127 127 127 127 127 127 127 127 | - | 1 10 36
 15  176 8  0  full   1021 | 127 127 127 127 127 127 127 127 | - | 1 10 74
 16  176 8  1  full   1667 | 128 128 128 128 128 128 128 128 | - | 1 10 63
 17  172 8  0  LSK     640 |   0   0   0 127 127 127 127 127 | [0, 1, 2] | 1 10 54
 18  172 8  0  full   1021 | 127 127 127 127 127 127 127 127 | - | 1 10 41
 19  172 8  0  full   1021 | 127 127 127 127 127 127 127 127 | - | 1 10 48
 20  172 8  1  full   1663 | 128 128 128 128 128 128 128 128 | - | 1 9 65
 21  168 8  0  full   1021 | 127 127 127 127 127 127 127 127 | - | 1 9 68
 22  168 8  0  full   1021 | 127 127 127 127 127 127 127 127 | - | 1 9 55
 23  168 8  0  full   1021 | 127 127 127 127 127 127 127 127 | - | 1 9 54
 24  168 7  1  full   1589 | 128 128 128 128 128 128 128   0 | - | 1 10 75
 25  164 7  0  C6      767 |   0 127 127 127 127 127 127   0 | [0] | 1 10 55
 26  164 7  0  C6      767 |   0 127 127 127 127 127 127   0 | [0] | 1 10 68
 27  164 7  0  C6      767 |   0 127 127 127 127 127 127   0 | [0] | 1 10 52
 28  164 7  1  full   1582 | 128 128 128 128 128 128 128   0 | - | 1 10 43
 29  160 7  0  C6      767 |   0 127 127 127 127 127 127   0 | [0] | 1 10 51
 30  160 7  0  full    894 | 127 127 127 127 127 127 127   0 | - | 1 10 48
 31  160 7  0  full    894 | 127 127 127 127 127 127 127   0 | - | 1 10 52
DP cycles by kind: {'full': 20676, 'LSK': 6026, 'C6': 3068} passes: {'full': 18, 'LSK': 9, 'C6': 4}
phase totals {'IN': 6017, 'PREP': 1, 'DP': 29770, 'ARG': 32, 'BT': 1756, 'OUT': 5000, 'TAIL': 2, 'DRN': 316} 42894
```

### PAT5 pass x skip list
```
pass  w  nR wrp kind  DPcyc | reads/chunk0..7 | skipped chunks | ARG DRN BT
  1  188 8  0  full   1021 | 127 127 127 127 127 127 127 127 | - | 1 10 62
  2  188 8  0  full   1021 | 127 127 127 127 127 127 127 127 | - | 1 10 56
  3  188 8  0  full   1021 | 127 127 127 127 127 127 127 127 | - | 1 10 67
  4  188 8  1  full   1610 | 128 128 128 128 128 128 128 128 | - | 1 10 60
  5  184 8  0  full   1021 | 127 127 127 127 127 127 127 127 | - | 1 10 59
  6  184 8  0  full   1021 | 127 127 127 127 127 127 127 127 | - | 1 10 53
  7  184 8  0  full   1021 | 127 127 127 127 127 127 127 127 | - | 1 10 70
  8  184 8  1  full   2049 | 128 128 128 128 128 128 128 128 | - | 1 10 68
  9  180 8  0  full   1021 | 127 127 127 127 127 127 127 127 | - | 1 10 73
 10  180 8  0  full   1021 | 127 127 127 127 127 127 127 127 | - | 1 10 51
 11  180 8  0  full   1021 | 127 127 127 127 127 127 127 127 | - | 1 10 83
 12  180 8  1  full   2049 | 128 128 128 128 128 128 128 128 | - | 1 10 49
 13  176 8  0  RSKIP   640 | 127 127 127 127 127   0   0   0 | [5, 6, 7] | 1 10 61
 14  176 8  0  RSKIP   640 | 127 127 127 127 127   0   0   0 | [5, 6, 7] | 1 10 65
 15  176 8  0  full   1021 | 127 127 127 127 127 127 127 127 | - | 1 10 52
 16  176 8  1  full   1887 | 128 128 128 128 128 128 128 128 | - | 1 10 77
 17  172 8  0  LSK     640 |   0   0   0 127 127 127 127 127 | [0, 1, 2] | 1 10 76
 18  172 8  0  LSK     640 |   0   0   0 127 127 127 127 127 | [0, 1, 2] | 1 10 59
 19  172 8  0  LSK     640 |   0   0   0 127 127 127 127 127 | [0, 1, 2] | 1 10 52
 20  172 8  1  full   1923 | 128 128 128 128 128 128 128 128 | - | 1 9 60
 21  168 8  0  RSKIP   640 | 127 127 127 127 127   0   0   0 | [5, 6, 7] | 1 9 63
 22  168 8  0  full   1021 | 127 127 127 127 127 127 127 127 | - | 1 9 69
 23  168 8  0  LSK     640 |   0   0   0 127 127 127 127 127 | [0, 1, 2] | 1 9 40
 24  168 7  1  full   1793 | 128 128 128 128 128 128 128   0 | - | 1 10 57
 25  164 7  0  C6      767 |   0 127 127 127 127 127 127   0 | [0] | 1 10 63
 26  164 7  0  C6      767 |   0 127 127 127 127 127 127   0 | [0] | 1 10 76
 27  164 7  0  C6      767 |   0 127 127 127 127 127 127   0 | [0] | 1 10 47
 28  164 7  1  full   1759 | 128 128 128 128 128 128 128   0 | - | 1 10 59
 29  160 7  0  full    894 | 127 127 127 127 127 127 127   0 | - | 1 10 58
 30  160 7  0  full    894 | 127 127 127 127 127 127 127   0 | - | 1 10 75
 31  160 7  0  full    894 | 127 127 127 127 127 127 127   0 | - | 1 10 74
DP cycles by kind: {'full': 26983, 'RSKIP': 1920, 'LSK': 2560, 'C6': 2301} passes: {'full': 21, 'RSKIP': 3, 'LSK': 4, 'C6': 3}
phase totals {'IN': 6017, 'PREP': 1, 'DP': 33764, 'ARG': 32, 'BT': 2000, 'OUT': 5000, 'TAIL': 2, 'DRN': 316} 47132
```

Skip summary:
- **LSK** (skips chunks 0,1,2; reads 3..7): PAT2 passes 5,6,7,8,9,11,12,13,17 (9 passes); PAT5 passes 17,18,19,23 (4 passes).
- **C6** (skips chunk 0; reads 1..6 of nR=7): PAT2 passes 25,26,27,29; PAT5 passes 25,26,27.
- **R-Skip** (reads chunks 0..4, skips 5,6,7): PAT2 none (seam sits in middle columns, consistent with CYCLE_PLAN.md L25); PAT5 passes 13,14,21. In v23.1 the seed slots are `rs_slot <= (p==11 || p==19)` (SCE.v L3292), i.e. the write-back passes 12 and 20 seed the checkpoint; pass 13,14 and 21 consume it; pass 15,22 read full (condition failed). Note CYCLE_PLAN.md L3.3 text mentions p==27 too, the shipped RTL has only 11 and 19.
- Skipping at wrp (write-back) passes (PAT2 p8, p12, LSK+wrp) skips chunks 0..2 too (128 reads on chunks 3..7).

**Evidence.** Sim logs on host4: $D2/p2/01_RTL/sim.log, $D2/p5/01_RTL/sim.log ("PAT2 PASS!, Sim. Cycle: 42894", "PAT5 PASS!, Sim. Cycle: 47132", 0 "Timing violation"); per-cycle logs $D2/p{2,5}/01_RTL/cyc.log (copies /var/tmp/cyc90_local/cyc2.log, cyc5.log; fields documented in /var/tmp/cyc90_local/cycmon.sv). Monitor + run script: /var/tmp/cyc90_local/cycmon.sv, run.sh; analysis: /var/tmp/cyc90_local/passes2.py. An earlier first run ($D1) with fewer fields gave identical totals. Recipe follows docs/acceptance/ev/kit/tasim.sh (vcs.sh cur, /path/to/share -> /apps lib path, +fsdbon dropped).

**Remaining uncertainty.** (a) Monitor's last log line is the clock edge after $finish, so use lines 1..42894 / 1..47132 (done; tool prints c=N+1 in its final block). (b) The LSK vs C6 label is inferred from `lk` + `c6m` + width window, not from separate LSK/C6 internal strobes; skipped-chunk sets (0..2 vs 0) distinguish them unambiguously. (c) S_IN includes seam-0 DP; the input phase cannot be split further without more probes. (d) PAT7 (hidden IMG02) not measured, out of scope. (e) A "per-row partial skip" (e.g. a redo) was not seen: every pass reads each chunk for 127/128 rows or 0.

## Item 2. DC macro area 1,947,604 vs APR 1,470,781.7 um^2

**Conclusion.** Both numbers are right; they measure different boxes of the same 28 macros.
- DC (02_SYN/SCE_syn.area): "Macro/Black Box area: 1947604.3125" = 28 x Liberty cell area 69,557.294 (sram_1024x8_t13_slow_syn.lib L214-215 `cell(sram_1024x8_t13){ area : 69557.294`) = 1,947,604.2 (28*69557.2943). 69,557.29 = LEF SIZE 287.51 x 241.93 = 69,557.29 exactly (sram_1024x8_t13.vclef L25), i.e. the full frame including the 17.2 um ring.
- Innovus (04_APR/Report/summaryReport.rpt L21, L4309): "Total area of Macros: 1470781.712", 28 instances = 52,527.918 each. This equals the LEF **box in the OBS layer OVERLAP** (sram_1024x8_t13.vclef L463-465), coordinates left out. So Innovus counts only the inside-ring core (ring 17.2 um on each side excluded), formula: A_APR = (W-2r)(H-2r), r=17.2, W=287.51, H=241.93; difference per macro 69,557.29 - 52,527.92 = 17,029.4 (ring band), x28 = 476,822.6.
- Check: 1,947,604.3 - 1,470,781.7 = 476,822.6 = 28 x 17,029.38.
- Which is "the macro area" for AT? Die area (2,677,466.878 um^2, summaryReport) is what counts; physical placement uses the full 287.51x241.93 frame (ledger L1948: 28 frames, 1,943,819 after shared same-net rings; LEDGER L7309 "28 SRAM 1,947,604.24 (72.74%)" in census). The 54.932% in summaryReport = 1,470,781.712/2,677,466.878 uses the inner area, so "SRAM = 54.9% of die" understates (frame-based is 72.7%).
- Note: the *_ant.lef has no SIZE; the geometry is in sram_1024x8_t13.vclef (04_APR/final.dat/libs/lef/, init_lef_file in SCE.globals L105 loads both).

**Evidence.** commands: grep area .lib (/var/tmp/o1cyc.l6fi/v3/1151_final/sram_1024x8_t13/sram_1024x8_t13_slow_syn.lib:215); grep SIZE/OBS on 04_APR/final.dat/libs/lef/sram_1024x8_t13.vclef (L25, L463-465); python: solving for the width of the ring gives the inset of that box.
**Remaining uncertainty.** That Innovus's summary "Total area of Macros" uses the OVERLAP OBS box is inferred from exact numeric match (to 0.001 um^2), not from Cadence documentation.

## Item 3. Where SB=80 comes from (C96 model)

**Conclusion.** SB is the threshold column of the R-Skip precondition ("previous seam's max column must be below SB", RTL `if (bcol>=56) rs_hi<=1`, SCE.v L3336; a14c uses 56 = 72 - 16). SB=80 = 96 - 16 was first derived by O2 in commit 3499707f (Thu Dec 17 2026 17:46:08, "O2: C96 stop-loss: legal SB = 80 (cut-relative margin 16)"), text in exp/o2/model/C96_STEP1.md L50-54 ("### Legal SB"). It is a paper derivation from the C72 RTL, not simulated nor implemented for C96:
- skip pass uses a floating cut: logical column = C - s, `rs_off = pend[1:0]` (s<=3), `rs_lane = 24 - s`;
- `rs_hi` (bcol>=56) leaves 16 columns margin = s<=3 + 4-column DP lookahead past the cut + bq granularity 6 columns + a guard (the file does not itemise the guard; 16-3-4-6 = 3 implied);
- every part is measured relative to the cut, so translating C72 -> C96 keeps the margin: SB = 96 - 16 = 80.
The previous commit c659d11f (17:44:09, "C96 step 1 model") left SB as the single unknown: C96_STEP1.md L13 "It is the one unknown: a14c uses 56 = 72 - 16. The SB that C96 can legally use still has to be derived from the RTL"; its table (L18-21) lists SB 80 (-3.15% PAT2+5, 5 beats) next to SB 84-94 (-3.80%) which is the reading closest to Astra's -3.87% and is rejected as "no basis in the RTL" (L54).
Searched: docs/LEDGER.md (grep SB|cut-relative|bcol>=56|rs_hi: no SB=80 derivation, only L11000 C6/R seed bug), NOTES.md, LEMMAS.md, exp/o2/CYCLE_PLAN.md (L82 documents the C72 value 56 and the rs_hi source), git log (both commits), exp/o3/rows/c96kit (no such dir; the kit is exp/o3/c96kit, grep SB: no hits, flow scripts only), exp/o2/model/c96.py.
**Remaining uncertainty.** The 3-column guard is not itemised in the source; C96 was stopped (rs4 infeasible at 1.600) so SB=80 was never validated in RTL or sim. exp/o2/model/c96.py L3 states the same convention ("SB = C-16 like a14c 56 = 72-16"), so the model only inherits the C-16 rule; it is not an independent derivation.

## Item 4. LVS 79 ports vs 77 signal pins

**Conclusion.** 79 = 77 signal bits + 2 power ports (VDD, VSS). Not a discrepancy.
- 05_POST/SCE_pr.v top module SCE (L1016) declares 8 ports: i_clk(1), i_rst(1), i_seam_num[7:0](8), i_in_data[31:0](32), i_in_valid(1), o_in_ready(1), o_out_data[31:0](32), o_out_valid(1) = 77 bits. VDD/VSS are not in the netlist port list (PG-less netlist; grep finds no VDD/VSS port declaration at top).
- ICV LVS (docs/report/shots231/icv_lvs_errors.txt L231 "79 Matched ports", L487 "79 0 0 Total ports"; 0 unmatched schematic/layout ports L228-230): config L626 `define_global_nets_as_top_ports = true`, L583 global nets {DVDD VDD DVSS VSS}, and L499-500 "Group 1 - VDD (used)", "Group 2 - VSS (used)" show the two power nets being promoted to top ports in the PG netlist/layout. 77 + 2 = 79. Innovus summaryReport L271 reports "Special Net: 2" (VDD, VSS) and 0 unplaced IO pins, consistent.
- The unmatched-port errors (31 schematic / 83 layout) are SRAM black-box ports only (L75-76), unrelated.
**Evidence.** O1 RESULT.md L21 "79 ports". Python count of the SCE module header in SCE_pr.v: ports [i_clk,i_rst,i_seam_num,i_in_data,i_in_valid,o_in_ready,o_out_data,o_out_valid].
**Remaining uncertainty.** The ICV report does not print the names of the 79 ports one by one, so "the other 2 are VDD/VSS" is derived from 77+2, the global-net config, and the VDD/VSS groups, not from an explicit port list. The "77 signal pins in Innovus" figure was not found as a printed number in summaryReport.rpt; it is the bit count of the netlist ports.
