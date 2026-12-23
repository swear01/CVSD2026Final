# v10 (v27.4, design v7.3) result

| Item | Value |
|---|---|
| Period, cycles, die | 1.58 ns, 59,648 (PAT2 29,152 + PAT5 30,496), 3,462,062.304 um^2 (2304.6 x 1502.24 um, 144 rows) |
| AT for PAT2 + PAT5 | 3.26278e11, -15.40 % against v6 (3.85667e11) |
| Submitted | 2026-12-23 09:32, ADFP and COOL attempt 8; hashes at the end of `accept_tar.txt` |

- RTL: new, `01_RTL/SCE.v` is made from the five files in `flow/v10/rtl` by `flow/v10/mkrtl.py`, which removes the debug blocks. Checked: same bytes. The five files are a frozen folder (06:54 on 12/23, checksums in `rtl_freeze.md`), not a commit of the working branch.
- Synthesis: CYCLE 2.30, uncertainty 0.40 during compile and 0.1 in the reports: setup +0.26, hold +0.07 ns. Repeated from the packed RTL: same netlist. RTL against this netlist (SRAMs as black boxes): equivalent at 19,522 points (`rtl_freeze.md`).
- Layout: `flow/v10/apr`, settings of the last run in `layout_settings.txt`. The clock buffer of two inverting cells (CLKINVX4, then NOR2X4 with both inputs tied) in front of each SRAM is inserted with Innovus commands before clock tree synthesis (TA #999236, #1000298). No clock cell was changed by hand after clock tree synthesis; the optimiser itself resized 102 clock cells within their family and added 10 (1,186 cells after clock tree synthesis, 1,196 at the end, `clkcheck.txt`, `clock_cell_changes.txt`).
- Hand edits after routing, new in this version, all with Innovus ECO commands (`flow/v10/apr/edits`): five repeaters in front of three address pins of image SRAMs, one address register changed from DFFQX2 to DFFHQX4, nine data cells resized, and one data flip-flop (`fa_reg_1__7_`) changed from EDFFTRXL to DFFTRX4 because its unused QN pin broke LVS. Its enable was tied high, so the function is the same (TA #995132). The clock net of this flip-flop has the same 11 pins as before.
- STA at CYCLE 2.900: setup +0.307, hold +0.011 ns, 0 violations. At 1.58 ns without uncertainty: worst setup +0.002 ns in Innovus. At 1.56 ns setup fails by 0.018 ns. Smallest SRAM low pulse in the simulation SDF 0.941 ns, limit 0.895 (`signoff.txt`).
- Physical: Innovus DRC, connectivity and antenna 0; ICV DRC clean; ICV LVS raw FAIL on the SRAM black-box ports only, 0 unmatched instances and nets (`lvs.txt`).
- Formality, DC netlist against layout: 19,522 pass, 0 fail.
- Post-layout simulation: PAT0-5 at 10 ps and 1 ps, 12/12 PASS, 0 timing violations (`sims.txt`). From the packed archive: `accept_tar.txt`. All with the course testbench version 3.
- RTL regression with our own test bench: 4,308 runs, 0 failures, 1,327 different images, 1,180 runs with gaps in the input (`rtl_regression.txt`). The report counts the 1,294 images run at 32 seams besides PAT2 and PAT5.
- Reset and unknown start values: 2,704 reset runs, 0 failures (RTL). Final layout netlist with unknown values forced into the retry registers: 39/39 PASS; 45/45 reset runs PASS at 1.58 ns.
- ADFP: synthesis from the packed RTL gives the same netlist; the restored database gives the same netlist, SDF, timing and checks; 14 files were generated again there and packed; 45 checks PASS, 30 simulations, 0 timing violations. The result was read on the ADFP screen. After this check only the report PDF in the archive was replaced; the other 64 files are byte-equal. `package_check.txt` is the same check run at home before.
- Rule check: `rule_check.md` (working notes, points marked open there were closed later), final verdict `rule_check_final.md`.
- The report text is in `docs/report/v10`, with the author line removed; the submitted PDF has it.

## Correction to an older report
The v9 report says in section 1.2, item 6: "No value saturates or wraps". This is wrong. No stored cost saturates or wraps, but the new value at a border column can reach 16,575 and is cut to 14 bits for the check. This can only repeat a half without need (extra cycles); it cannot hide a difference. The v10 report has the correct text. That it cannot hide a difference is shown by hand, not by a tool; a model with the same cut found no missing repeat on 454 images.

## Known open points
- Thin margin: the slowest SRAM output comes after [lib value] ns, above our own limit of 1.570 ns and 8 ps below the period. In a period sweep with one image 1.574 ns still passes; at 1.570 ns the output is wrong.
- The raw LVS result is FAIL as described above, the same kind as in v6.
- The start-up from unknown values depends on the netlist, so each new layout needs the 39 runs again.
- Hold fixing put in 24 delay cells, 13 of them on `i_in_data`. These and the resized and added clock cells are allowed by our reading of the TA answers; no answer names them.
- The hidden image PAT7 cannot be measured. On 149 real photos the mean is 32,030 cycles against 48,156 for v6 (RTL).
