# v7 rules audit (2026-12-23 00:50 CST)

Checked: `v7/rtl` at e11174c9, `v7/syn`, `v7/apr`, layout `a2u80` (host2, RTL of 23:10), DC runs c19r to s20p.
Sources: `P n` = course slides `docs/materials/115-1_final.pdf` page n. `#id` = TA answer in COOL topic 544882. `ANN` = TA summary announcement 559221 (12/19). `DL` = announcement 559810.
Forum copy used: 2026-12-23 04:25 (`host1:/var/tmp/cvsd_rulechk/cool_1223`), newest entry #1001610. **Read the forum again before a submission** (ANN asks for this until the deadline).
Status: OK = checked on v7 with the evidence given. **BAD** = breaks the rule if submitted. TODO = can only be checked on the final netlist or layout, with the check to run.

## Open items, most important first
| # | Item | What to do |
|---|---|---|
| 1 | Latch storage (`v7/scratch_astra/latch/`) is forbidden, S1 | Do not merge. Flip-flops and the given SRAM only |
| 2 | `syn_v7.tcl` changes the TA script outside the allowed section, C1, C2 | Final netlist from `v7/flow_pack/syn/syn.tcl` |
| 3 | `fixhold.tcl` compiles in a second DC session, C3 | Never for a final netlist |
| 4 | Setup negative at the reported CYCLE: DC (c21h -0.66, s19p -0.14, s20p -0.05) and layout a2u80 (-0.057 at 2.90), C5, L2 | Report at a longer CYCLE: DC reports and SDF from the unchanged netlist, layout re-timed with a larger `SIGC` |
| 5 | Post-layout simulation of a2u80 hangs, V2 | Needs the synchronous-reset netlist. The run with changed RN limits (`CELLV`) is diagnosis only |
| 7 | Unanswered on 12/23 04:25: Q200 clock cell swap (#1001610, L18), Q199 constants chosen by cycle counts of the public patterns (#1001481), Q198 delay cells on input paths (#1001470) | Read the answers before a submission; a "no" to Q200 also hits v6 |
| 6 | Closed: `o_in_ready` now falls after the last word, R5 | Final RTL be030e1e |

## RTL
| ID | Rule | Source | v7 | Evidence |
|---|---|---|---|---|
| R1 | `i_rst` is a synchronous active-high reset. It must not be registered, or delayed by a cycle in any other way, before use; same I/O behaviour is no excuse | P18, #998745, #998747, #999239, #999362 | OK | `rst` is a plain wire from `i_rst` in all modules; the only right-hand-side uses are `start & ~rst` in bt.v, which is a reset itself |
| R2 | `o_in_ready` and `o_out_valid` are 0 after the first `i_clk` edge that sees `i_rst` = 1 | #999241, #1000301, #1000333, ANN | OK in RTL, TODO gate and post | Monitor on TA testbench v3, PAT0: both 0 from the first edge. Repeat with the netlists: retiming may move registers |
| R3 | Clock gating must not stop a register from being reset at its first clock edge | #999238 | TODO | R2 monitor on the gate netlist plus first-X check. DC puts the reset into the ICG enable |
| R4 | A word is taken only when `i_in_valid` and `o_in_ready` are both 1 | #998917 | OK | `inv <= i_in_valid & rdy & ~indone` |
| R5 | `o_in_ready` = 1 means "ready to accept". The waveform on P20 shows it falling after the last word | P18, P20 | OK, one cycle late | Final RTL be030e1e: `rdy <= ~(indone \| (inv & ieor & (&irow)))`. `rdy` is still 1 for one cycle after the last word is taken; a word sent there would be dropped. The TA testbench sends none |
| R6 | Outputs change only at the rising edge of `i_clk`; no masking of outputs with `i_rst` | P22, #1000301 | OK | `rdy`, `ov`, `od` are registers |
| R7 | Posedge flip-flops, no internal tri-state, no parallel drivers | #981740, #1000853, #989258 | OK | Scan in `flow_pack/mkrtl.py` |
| R8 | No simulation-only initialisation or behaviour (`initial`, `$readmem`, force, delays, stage-specific bypass) | #1000853, #1000694, #999960 | OK in the single file | Only `ifdef DBG` holds `$write/$finish`; `mkrtl.py` removes it and stops on anything else |
| R8b | The same functional clock mechanism runs in RTL, gate and post-layout simulation; no stage-only bypass | #999960 (A158) | OK | `SCE.v` of v7 and of v6 tests no stage macro (`GATE`, `POST`, `FSDB`); every SRAM is clocked by `i_clk` in all stages, clock gates come from synthesis of enables |
| R9 | No limit on the seam cost taken from the public images; no stored image data; any image and 8 to 32 seams | #986524, #987235, #996056, #999960 | OK | M needs 14 bits: the straight candidate adds at most 255 per row, so F <= 63 x 255 = 16,065 and G <= 64 x 255 = 16,320, both < 16,384. F + G <= 32,385 < 32,768 (15 bits) |
| R10 | Bottom-row ties: smallest column. DP ties: top, top-left, top-right | P12, #987235 | OK by test | 392 images x 32 seams and PAT0-5. v7 decides ties with keys, so keep the tie-heavy fuzz images in the final regression |
| R11 | At most 2,500,000 cycles per pattern | P27, ANN | OK | about 32k |
| R12 | Registers without reset must hold valid data before use | #998921 | OK in RTL | No reset on data registers; the gate simulation proves it (V2) |
| R13 | An architecture change needs its own RTL and synthesis, not an APR ECO | #999960 | OK | v7 is a new RTL |

## Storage and SRAM
| ID | Rule | Source | v7 | Evidence |
|---|---|---|---|---|
| S1 | **No latch cells for data storage**, also not for time borrowing. Clock-gating cells TLATNCA* are allowed | #985659, #999960, #979385, #985768 | OK in `v7/rtl`; **BAD** for `scratch_astra/latch` | s19p netlist: 510 TLATNCAX12, no other TLAT. That latch version uses TLATNX1 + CLKAND2X12 and latch banks |
| S2 | At least one given SRAM, really used, present in netlist and layout; flip-flops may store data | P23, #987231, #1000853 | OK | 32 x `sram_1024x8_t13`; no upper limit on the number |
| S3 | SRAM files unmodified, LEF from `1151_final_v3` | #985768, ANN, #983539 | OK | LEF sha eceaf71e in the database = TA v3; GDS, lib, db, ant.lef equal. `sram_1024x8_t13/` in this worktree still has the OLD LEF: never use that one for APR. Better keep the original LEF file name (now `..._v3.vclef`) |
| S4 | SRAM GDS outlines must not overlap | #986524, #997118 | OK on a2u80 | 0 overlaps, smallest gap 0.6 um |
| S5 | CEN, WEN and address known whenever an access may happen after reset; unknown data only into unused locations | #999369, #999692, #999699, #999688, #1000977 | OK by reading, TODO gate and post | CEN of all 32 macros is set to 1 by reset. Columns 188-191 are written with old queue data and never used |
| S6 | SRAM minimum period and pulse widths checked by Innovus itself, never disabled | #994081, #1000976 | OK on a2u80 | `min_pulse_width.rpt`, `clock_checks.rpt` clean at 2.90 |

## Synthesis
| ID | Rule | Source | v7 | Evidence |
|---|---|---|---|---|
| C1 | `syn.tcl`: only the section "YOU CAN ONLY MODIFY HERE" may change | #981740, #1000339 | **BAD** | `syn_v7.tcl` is a rewritten file with run-time knobs |
| C2 | Keep the original `search_path` and HDL import (`read_file`, `elaborate`, `link`), or replace `read_file` by `analyze` | #1000339, #998926 | **BAD** | `search_path` differs. The LBR-0 error at `elaborate` is accepted (#1000411) |
| C3 | One DC session for import, compile and hold fix. A second session may only write reports and SDF | #1000608, #1000684, #1000863 | **BAD** for `fixhold.tcl` | Used on c21h only; a2u80 used the normal netlist |
| C4 | SDC: change only CYCLE. No false path, multicycle, case analysis or changed I/O delay, not even for a while | #981673, #992224, #993691, #999695, #999960 | OK | `v7/syn/SCE_dc.sdc` = TA v3 except CYCLE |
| C5 | Setup slack >= 0 in the submitted report, worst-case library | P27, #994089, ANN | **BAD so far** | See open item 4. Longer CYCLE with reports read back from the same netlist: #992235, #995160 |
| C6 | Temporary constraints only stricter, removed before reports, SDF and netlist | #992211, #994578, #997056, #999858, #999695; `set_max_delay`: question #991248, answers #992211 (A51) and #999703 (A149) | OK | Uncertainty 0.30 or 0.1 during compile, 0.1 after. With BLKGRP=1, path groups g_u_bt, g_u_meet, g_u_dp exist only during compile: `remove_path_group` puts all paths back in `i_clk` (checked on n1g_2.00) and the SDC has no `group_path`. `set_min_delay 0.55` from ungated to gated flip-flops only, no input ports, removed by `reset_path`. With `ICGE=0.35` (mksyn.py, default off) a temporary `set_max_delay` of CYCLE - 0.35 on the clock-gate enable pins during the incremental compiles: slack on fbn_2.30u0.40 drops by 0.350 on all 490 pins, also from input ports; removed by `reset_path -to` the same pins (the general `reset_path` does not remove it). Proof lines `ICGE STRICTER` and `ICGE REMOVED` in `dc.log`; no TA answer names enable pins |
| C6b | A higher setup uncertainty does not permit smaller I/O delays, neither in synthesis nor in APR; a temporary `set_max_delay` must not be looser than the requirement of the clock in force **during the optimisation** | #998747 (A117), #999695 (A143), #999703 (A149) | OK | I/O delays are never changed. `ICGE` sets CYCLE - 0.35 with the compile clock in force: 0.350 tighter on all 490 pins |
| C7 | Allowed: `-retime`, `set_register_merging false`, `set_dont_retime`, clock gating style, `set_dont_use`, critical range, `set_min_delay`, hold-only compile | #997050, #998922, #985768, #989268, #992231 | OK | `set_clock_gating_objects -exclude` has no answer of its own; v6 used it too. It loosens nothing |
| C8 | No clock buffers added by hand in synthesis | #1000980 | OK | None |
| C9 | Keep `set_fix_multiple_port_nets -all -buffer_constants` | #1000857 | OK | Present |
| C10 | No hand edits of the synthesised netlist | #989258 | OK | a2u80 `netlist.v` has the same sha as the DC output of c21h |
| C11 | SRAM setup and hold visible in the DC timing reports or SDF | #988483 | TODO | `pack7.py` counts SRAM SETUP/HOLD entries in `SCE_syn.sdf` |
| C12 | `dont_use` cells (RF*, RFRD*) not in the netlist; constants through tie cells | #981751, #982453 | OK on s19p | None found |

## Layout
| ID | Rule | Source | v7 | Evidence |
|---|---|---|---|---|
| L1 | APR SDC = TA SDC with only CYCLE changed. After CTS the ideal clock and latency may go; I/O delays, load, drive and fanout stay | #981751, #984078, #986506, #1000857 | OK | Saved SDC of a2u80 is identical to that of the submitted v6 (except the header) |
| L2 | Setup and hold >= 0 at the reported APR CYCLE, propagated clock, SI on, slow library | P27, #1000857, ANN, #1000680 | **BAD on a2u80** | Setup -0.057 (3 paths to `o_out_data`), hold +0.005. Longer sign-off CYCLE on the routed database: #998351 |
| L3 | Post-sim period may be shorter than CYCLE, but at least 1 ns | #994571, #995160, #996043 | OK | |
| L4 | Path groups and slack adjustments only for optimisation, gone before timing, SDF and database | #993690, #995139 | OK | `path_groups.rpt` empty, no `setPathGroupOptions` in the saved mode |
| L5 | `setOptMode` target slacks (and all slack adjustments) back to 0 **before** the final timing, SDF, export and `saveDesign`: （原文略，見課程討論區 #991015） | #991015 (A48) | **Required; v6 and all layouts before 12/23 04:47 break it** | v6: 0.035 / 0.01 left in `SCE.mode`; reported slack does not depend on it. `finish.tcl` resets both since 04:47, `cand.sh` refuses a database that keeps them |
| L6 | Same settings for reports, SDF and database | #994582, #996024, ANN | OK | SI slack 3/3 saved, SDF written at CYCLE 2.90, the guide clock is made only after the export |
| L7 | No `update_io_latency`, no hand-made clock latency | #985664, #988518 | OK | `update_io_latency false`, both `latency.sdc` empty |
| L8 | No parasitic or derate scaling | #999960 | OK | RC factors 1.0 as in v6 |
| L9 | SDF without `-interconn nooutport`, `-exclude_disabled_arcs` | #999695 | OK | Plain `write_sdf` |
| L10 | One VDD and one VSS ring, 2 um; at least one vertical stripe set with VDD and VSS **exactly** 2 um each, other widths may be added (option b of Q192); follow pins; core filler | P28, P29, #1000978 (A192) | OK | Measured in the DEF of s72j and v71i_70: rings M7/M8 2.0, all vertical M6 stripes 2.0 (19 VDD, 27 VSS). v6: `addStripe -width 2` for both sets. Fillers 100 % |
| L11 | All signal pins placed | #999851 | OK on a2u80 | 0 unplaced pins |
| L12 | DRC and LVS 0 errors. LVS is judged from `SCE.conn.rpt` and `SCE.geom.rpt`; `verifyConnectivity -type all` without `-noAntenna` | P29, #984078, #1000302 | OK on a2u80 | All three reports clean. ICV: DRC clean, LVS only SRAM black-box ports as in v6 |
| L13 | Antenna violations can be waived, the report must be there | #987658, #1000302 | OK | 0 |
| L14 | Netlist and SDF straight from Innovus; ECO only with Innovus commands, function unchanged | #989675, #995132 | OK | No ECO yet |
| L17 | Useful skew: CCOpt skew groups and target insertion delays are allowed when the final STA and SDF use propagated clocks | #994572, #1000680 | OK | |
| L18 | Clock duty: one inverter pair in series per SRAM clock pin, inserted by Innovus commands, is allowed; no dummy loads; pulse and period checks stay on. Swaps with `ecoChangeCell` that move the duty cycle: **uncertain** | Pair: #999236 (A129), #1000298 (A161). Swap: Q200 (#1001610) has no answer; #989675, #995132 allow equal-function cells in general | Pair OK. **Swaps not used in a submission** | v6 has such swaps. v7: no hand change, or the pairs (CLOCK PAIR RULE below). `flow_pack/clkcheck.py` and `cand.sh` refuse every other layout |
| L19 | Source latency that CCOpt makes by itself must be kept | #997106 (A96) | OK, does not occur | `update_io_latency false`, so none is made |
| L20 | CPPR must not hide a real delay difference between distinct clock paths | #1000857 (A187-5) | OK | One clock, one tree; CPPR only on the common part |
| L15 | Tie cells for constants | #982453 | OK | `addTieHiLo` |
| L16 | Max cap, transition and fanout clean after APR | #997128, #1000689 | OK on a2u80 | 0 |

## Simulation
| ID | Rule | Source | v7 | Evidence |
|---|---|---|---|---|
| V1 | TA testbench v3, only PERIOD changed, in steps of 0.02 ns; `I_DELAY` 1 | #992222, ANN | OK | `v7/apr/sim.sh` checks sha 28435f2a. `00_TB` in this repo is the OLD testbench without `I_DELAY`: do not use it. Allowed: 1.60, 1.62 ... not 1.65 |
| V2 | PAT0-5 pass in RTL, gate and post without timing violation. Only reset-caused ones in the first 10 cycles are excused, X-propagation ones are not | P27, #996024, #998921 | **BAD on a2u80**, TODO | All timing checks on, original cell models, unchanged SDF |
| V5 | Setup violations from a faster core clock during reset are not excused; only those directly caused by reset or power-up in the first 10 cycles are | #1001370 | OK | v7 has one clock and 0 timing violations |
| V3 | The hidden image runs at the same reported period | #983557 | TODO | Fuzz images on the post-layout netlist |
| V4 | Filelists: change only the bottom section | P26 | OK | v6 files. v7 has no hand-placed cells, so the `-v tsmc13_neg.v` line in `rtl_sim.f` can go; it does no harm |

## Package
| ID | Rule | Source | v7 | Evidence |
|---|---|---|---|---|
| K1 | ADFP `cvsd_hw_team055_final_v7.tar.gz` in `<team home on ADFP>/`, COOL `team055_final_v7.tar.gz`, both contain `team055_final/` | P30-33, #1000605 | TODO | `pack7.py` |
| K2 | File list of P30 and P33; `SCE_postRoute*.summary` unzipped; Innovus DRC report named `SCE.geom.rpt` | P30, P31, #999850, #998699 | TODO | `pack7.py` stops on a missing file |
| K3 | RTL, filelist, spec and report equal in both packages | P33 | TODO | `pack7.py` compares |
| K4 | `design.spec`: the periods really simulated; time = PAT2 + PAT5 for each stage | #992222, #996030, ANN | TODO | `mkspec.py` takes them from the simulation logs |
| K5 | Area = Innovus die area | #978271, #984078, ANN | TODO | `Total area of Chip` in `summaryReport.rpt` |
| K6 | Report PDF in **English**, single column: algorithm, hardware, APR results with layout, DRC and LVS pictures, performance | P34, #1000302 | TODO | A Chinese text can only be a draft or a README |
| K7 | Deadline 2026-12-23 23:59:59 on both servers; late = 0 points. Corrections after the deadline of names, hierarchy, missing files or a content mismatch between COOL and ADFP cost 5 points | P35, DL | TODO | |
| K8 | Keep scripts, original logs and intermediate files until grading ends | #1001154 | TODO | Archive as for v6 in `~/.local/share/cvsd-final-evidence/v7/` |
| K9 | A re-run on ADFP is strongly advised. Restoring our netlist and database there is accepted **only if** all required reports and deliverables are generated again there and all checks and simulations pass there | DL, #1000312, #1000335 (A171) | TODO | Package check kit `v7/flow_pack/adfp/` (restore, reports, simulations) plus the layout check kit (DRC, LVS) |
| K10 | ADFP machines: one fixed VM per account (last digit; one VM for the team account), 24 GB and 16 cores per person, no parallel APR runs: one fixed VM for each account, no parallel use of several machines, one APR run at a time (our summary, 原文略). Under 100 GB on /path/to/share, else the account is suspended | announcement pasted by the user 12/13 04:30 (not on COOL; maybe Discord), COOL 554139 | OK | `flow_pack/adfp_run/start.sh` refuses a second run and more than 16 threads |
| K11 | Team member no. 1 submits on both sides | #994082 (A69), #998350 (A110) | OK | The user is member 1: the ADFP team account and his own COOL login |
| K12 | Which version counts on ADFP, and whether older files may stay: **no source says so** | none; #1000605 and HW1 announcement 534940 only ask for a higher version number | Open | Keep the old file, use a higher number, same number on both sides |

## CLOCK PAIR RULE (user: very important, 04:43). Holds for v7.2, v7.3 and the aggressive version
Sources, TA [name] on NTU COOL:
- #999236, 2026-12-19 15:01 (A129): （原文略，見課程討論區 #999236）
- #1000298, 2026-12-21 12:35 (A161): （原文略，見課程討論區 #1000298）
Rule
1. The SRAM clock low time is lengthened ONLY by one pair of inverters in series per SRAM CLK pin (32 pairs with 32 SRAMs), inserted by Innovus commands. Allowed cells: INVX, CLKINVX, and NOR2 with both inputs tied together (named in Q129, rule checker: PASS). Default since 04:52: CLKINVX4 > NOR2X8, inserted before CTS. duty.tcl's swap by ecoChangeCell is not used any more.
2. Automatic check on the final netlist, required for the package: each SRAM CLK pin driven by its own pair; the pair drives nothing else; no clock cell without a real load; pair cell types equal to the inserted types; clock instance list after CTS + insertion against the end, differences only by the tool's own optimisation, listed. Any miss = not packaged.
3. Period: low >= 0.887 is no longer the expected limit. Still required: SRAM high pulse, SRAM minimum period, clock-to-Q + setup (1.536 at the earliest), hold, period a multiple of 0.02.
4. Count area, added delay and clock difference per SRAM of the pairs; compare insertion before and after CTS by failing paths and total negative slack after ctsopt.
