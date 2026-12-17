# Independent rule audit: team055_final_v23.1_1600.tar.gz (sha256 ee4508ec…)

Scope: read-only; inputs limited to package, spec PDF, official 1151_final tar, TA answers. Nothing re-simulated; scratch in /var/tmp/rulechk.vpCn/.

| # | Rule (source) | Evidence | Verdict |
|---|---|---|---|
| 1 | Submission tree 01_RTL/02_SYN/03_GATE/04_APR/05_POST/reports (spec p.30-33) | tar listing: all required files present; top dir team055_final | PASS |
| 2 | 04_APR/Report has the 6 required reports | summaryReport.rpt, SCE_postRoute(.hold).summary, SCE.geom/conn/antenna.rpt present (+ extra Q25_nooverlap.rpt, harmless) | PASS |
| 3 | Tar naming `teamID_final_vk.tar.gz` / `cvsd_hw_teamID_final_vk.tar.gz` (spec) | name is `team055_final_v23.1_1600.tar.gz`; "v23.1_1600" not a plain vk | UNCLEAR (rename to match pattern before upload) |
| 4 | COOL tar needs reports/team055_report.pdf (spec) | not in package (package is ADFP-style tree) | UNCLEAR (confirm separate COOL tar has it) |
| 5 | design.spec fields match template/files | values only after colon differ; area 2677466.878 = summaryReport Core/Chip area | PASS |
| 6 | AT = period × sim time × area; times consistent | 900260/10 = 234067.6/2.6 = 144041.6/1.6 = 90026 cycles; 144041.6 × 2677466.878 = 3.85667e11 | PASS (arithmetic) |
| 7 | Cycle count 90026 / PAT2+PAT5+PAT7 and sim pass | not re-simulated (no VCS allowed) | UNCLEAR (not independently reproduced) |
| 8 | Only bottom section of *_sim.f edited (spec) | diffs vs official: only SRAM .v line uncommented; rtl_sim.f adds `-v tsmc13_neg.v` below marker | PASS (rtl `-v` stdcell line: gray area, minor) |
| 9 | SDC/syn.tcl/TB differ only allowed (CYCLE only) | not shipped in package; DB func_mode.sdc = official with CYCLE 2.90 minus post-CTS-removable lines (ta-cool-rulings); no TB/syn.tcl to byte-compare | UNCLEAR (cannot byte-compare) |
| 10 | No set_ideal_network (Q21) | none in DB SDC / DC reports | PASS |
| 11 | No update_io_latency (Q19) | inn.cmd: `set_ccopt_property update_io_latency false` only | PASS |
| 12 | No set_clock_latency in final constraints (988518) | func_mode.sdc and latency.sdc: none; DC report shows original 0.5 ideal latency from official SDC | PASS |
| 13 | No multicycle/false_path/disable_timing (A64/A66) | none in final SDC; inn.cmd none in effect | PASS |
| 14 | No custom path groups remain (991015, A65, path-group ruling) | SCE.mode only default group; inn.cmd resets all 5 custom groups (r2o, reg2reg, SRAMQ_L, WINB, ICGE) ~line 5095 before save | PASS |
| 15 | No temporary constraint relaxation (A57) vs 0.1 uncertainty removal allowed in APR (A58) | inn.cmd lines ~5196, 8597, 11004, 15298: `set_clock_uncertainty 0` interactively at sim period; final DB has 0.1 @ 2.9 | UNCLEAR (A57/A58 ambiguity; internal analysis only) |
| 16 | No latch storage (Q20) | icgchk.py: every TLATNCA ECK net drives only FF CK (/CLKINV); no LAT/TLATX; FL is posedge FFs | PASS |
| 17 | No parallel std-cell outputs (989258) | drv.py: 0 multi-driver nets in SCE_syn.v and SCE_pr.v (regex approximation) | PASS (approximate) |
| 18 | No manual netlist edit of synthesized netlist (989258); Innovus ECO OK (989675, 991025) | 10310 FFs same names syn→pr, 4918 resized (optimizer); ecoChangeCell/ecoRoute in inn.cmd only | UNCLEAR-leaning PASS (full proof impossible) |
| 19 | RTL hand-instantiated std cells / ICG allowed (TLATNCA OK) | SCE.v instantiates DFFHQ/MX2/TLATNCA/DLY/… | PASS |
| 20 | Tie cells via tie insertion, RF*/TIE dont_use (ta-cool-rulings) | SCE_pr.v TIEHI 50 / TIELO 43 from tie insertion; syn netlist none | PASS |
| 21 | ANTENNA cells may be excluded from netlist (987659) | saveNetlist -excludeCellInst ANTENNA; geom/antenna clean | PASS |
| 22 | SRAM GDS no overlap (Q25) | own parser on SCE.gds: 28 SREFs, 287.51×241.93, 0 overlaps, min gap 0.60 µm | PASS |
| 23 | SRAM LEF original unmodified (ta-cool-rulings) | DB sram_1024x8_t13.vclef differs from provided tar (287.51×241.93 vs 271.51×225.93, +8,+8 shift); _ant.lef and slow_syn.lib identical | UNCLEAR (provided tar looks older than TA v3; cannot verify DB LEF = TA LEF byte-wise) |
| 24 | DRC/LVS/antenna clean (spec; perf=0 otherwise) | geom "No DRC violations", conn "no problems", antenna "No Violations Found", design.spec DRC 0/LVS pass | PASS (reports; ICV/LVS not re-run) |
| 25 | APR setup/hold non-negative (spec) | postRoute.summary WNS +0.363 TNS 0; hold WNS +0.005, 0 violating | PASS |
| 26 | SI-on / A76 requirement | DB SCE.mode: SIAware true, setSIMode 3/3, route_with_si_driven; A70/A76 text not verbatim in permitted inputs | UNCLEAR (rule text unverifiable; settings present) |
| 27 | CYCLE vs sim period consistency (Q22, 987657, 989248/50, Q38-2, A59) | DC 1.90 / gate 2.60 / APR 2.90 / post 1.600; shorter sim period allowed, but ratio 1.81× exceeds TA examples (~1.36×) | UNCLEAR (risk) |
| 28 | Post-sim period multiple of 0.02 (A54) | 1.600 | PASS |
| 29 | SDF annotated for SRAM, generated at final CYCLE (A59, 987231) | both SDFs annotate SRAM IOPATH/SETUPHOLD/WIDTH/PERIOD; timestamps match final summary | PASS (A59 inferred) |
| 30 | DC timing MET, single path group | SCE_syn.timing_max slack +0.01, min +0.09; only i_clk group | PASS |
| 31 | Netlist headers/tool genuine | syn: DC Y-2026.03 Dec 16; pr: Innovus 25.10 Dec 17 | PASS |
| 32 | Deadline/other | RTL has debug $display/$fatal and `ifdef RSK` (synthesis guards not checked) | UNCLEAR (minor) |

PASS: 22 · FAIL: 0 · UNCLEAR: 10 (rows 3, 4, 7, 9, 15, 18, 23, 26, 27, 32)
