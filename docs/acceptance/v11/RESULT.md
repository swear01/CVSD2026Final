# v11 (v27.5, design v7.3) result

| Item | Value |
|---|---|
| Period, cycles, die | 1.56 ns, 59,648 (PAT2 29,152 + PAT5 30,496), 3,462,062.304 um^2 (2304.6 x 1502.24 um, 144 rows) |
| AT for PAT2 + PAT5 | 3.22148e11, -16.47 % against v6 (3.85667e11) |
| Submitted | 2026-12-23 10:17, ADFP and COOL attempt 9; hashes at the end of `accept_tar.txt` |

- RTL, synthesis scripts and netlist: the same as in v27.4 (`flow/v10/rtl`, `flow/v10/syn`; `flow/v10/mkrtl.py` gives the packed `01_RTL/SCE.v`, same bytes). Synthesis repeated from the packed RTL: same netlist. RTL against this netlist (SRAMs as black boxes): equivalent at 19,522 points (`docs/acceptance/v10/rtl_freeze.md`).
- Layout: `flow/v11/apr`, settings of the last run in `layout_settings.txt`. The clock buffer of two inverting cells (CLKINVX4, then NOR2X4 with both inputs tied) in front of each SRAM is inserted with Innovus commands before clock tree synthesis (TA #999236, #1000298). No clock cell was changed by hand after clock tree synthesis; the optimiser itself resized 102 clock cells within their family and added 10 (1,186 cells after clock tree synthesis, 1,196 at the end, `clkcheck.txt`, `clock_cell_changes.txt`).
- Hand edits on data cells after routing, all with Innovus ECO commands. This list is from the submitted report:
  - as in v27.4 (`flow/v10/apr/edits`): five repeaters in front of three address pins of image SRAMs, one address register changed from DFFQX2 to DFFHQX4, nine data cells resized, and the data flip-flop `fa_reg_1__7_` changed from EDFFTRXL to DFFTRX4 for LVS (its enable was tied high, TA #995132; same 11 pins on its clock net);
  - new: 16 inverter pairs as repeaters behind outputs of `IMG_11` and `IMG_19`; one NOR gate copied (`V7_NOR_B`), it took over four loads; one buffer in front of `IMG_2/CEN` as a hold fix;
  - new: six data flip-flops changed from DFFQ to the faster DFFHQ and one from DFFHQ to DFFQ; five data cells resized; three with two equivalent inputs exchanged; input `A` of `U11410` moved to the same signal before its repeaters;
  - new: six data flip-flops moved to another place, 59 moved by at most 3.68 um.
  No edit changed a clock cell, and the final netlist passed the equivalence check again.
- STA at CYCLE 2.900: setup +0.308, hold +0.011 ns, 0 violations. At 1.56 ns without uncertainty: worst setup +0.001 ns in Innovus with crosstalk, +0.004 ns in PrimeTime. At 1.55 ns setup fails by 0.009 ns. Smallest SRAM low pulse in the simulation SDF 0.930 ns, limit 0.895 (`signoff.txt`, `signoff_table.txt`).
- Physical: Innovus DRC, connectivity and antenna 0; ICV DRC clean; ICV LVS raw FAIL on the SRAM black-box ports only, 0 unmatched instances and nets (`lvs.txt`).
- Formality, DC netlist against layout: 19,522 pass, 0 fail.
- Post-layout simulation: PAT0-5 at 10 ps and 1 ps, 12/12 PASS, 0 timing violations (`sims.txt`). From the packed archive: `accept_tar.txt`. All with the course testbench version 3.
- RTL regression with our own test bench (same RTL, run for v27.4): 4,308 runs, 0 failures, 1,327 different images, 1,180 runs with gaps in the input (`rtl_regression.txt`). The report counts the 1,294 images run at 32 seams besides PAT2 and PAT5.
- Reset and unknown start values: 2,704 reset runs, 0 failures (RTL). Final layout netlist with unknown values forced into the retry registers: 39/39 PASS; 45/45 reset runs PASS at 1.56 ns.
- ADFP: synthesis from the packed RTL gives the same netlist; the restored database gives the same netlist, SDF, timing and checks; 14 files were generated again there and packed; 45 checks PASS, 30 simulations, 0 timing violations. The result was read on the ADFP screen. After this check only the report PDF in the archive was replaced; all other files are byte-equal. `package_check.txt` is the same check run at home before.
- Compared with v27.4 the package has no `04_APR/final.dat/scheduling_file.cts`, because this layout database has none. Restore and all exports work without it.
- Rule check: `rule_check.md` (working notes, points marked open there were closed later), final verdict `rule_check_final.md`.
- The report text is in `docs/report/v11`, with the author line removed; the submitted PDF has it.

## Note on older reports
The border check of v7 to v9 has the same cut to 14 bits as v10 and v11; it can only repeat a half without need.

## Known open points
- Thin margins: worst setup +0.001 ns at 1.56 ns. In a period sweep with one image 1.556 ns still passes, 1.554 ns has setup violations, and from 1.548 ns down there is no correct output. The slowest SRAM output comes after [lib value] ns, 16 ps before the end of the period.
- The raw LVS result is FAIL as described above, the same kind as in v6.
- The start-up from unknown values depends on the netlist, so each new layout needs the 39 runs again.
- Hold fixing put in 24 delay cells, 13 of them on `i_in_data`. These and the resized and added clock cells are allowed by our reading of the TA answers; no answer names them.
- The hidden image PAT7 cannot be measured. On 149 real photos the mean is 32,030 cycles against 48,156 for v6 (RTL).
