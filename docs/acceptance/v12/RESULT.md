# v12 (v27.6, design v7.4) result

| Item | Value |
|---|---|
| Period, cycles, die | 1.56 ns, 59,501 (PAT2 29,037 + PAT5 30,464), 3,451,309.841 um^2 (2301.84 x 1499.37 um, 144 rows) |
| AT for PAT2 + PAT5 | 3.20356e11, -16.93 % against v6 (3.85667e11) |
| Submitted | 2026-12-23 13:06, ADFP and COOL attempt 10; hashes at the end of `accept_tar.txt` |

- RTL: new, `01_RTL/SCE.v` is made from the five files in `flow/v12/rtl` by `flow/v10/mkrtl.py`. Checked: same bytes. Compared with v11: counters and slab ends are decoded one step earlier, the end of a backtrace is seen earlier, reads wait for a border word only when one is on its way, and after a failed border check the windows of that half get a larger margin until the end of the image. PAT2 + PAT5 takes 147 cycles less. `rtl_freeze.md` has the tests of the frozen files (its lines on "A + j" are about another version; it also names a false alarm of a debug check, which is not in the submitted file).
- Synthesis: CYCLE 2.30, uncertainty 0.40 during compile and 0.1 in the reports: setup +0.25, hold +0.07 ns. Repeated from the packed RTL: same netlist. RTL against this netlist (SRAMs as black boxes): equivalent at 19,518 points (`rtl_freeze.md`).
- Layout: `flow/v12/apr`, settings of the last run in `layout_settings.txt`. The gap between neighbouring SRAMs is 0.25 um instead of 0.60 um, so the die is 2.76 um narrower and 2.87 um lower than v11.
- **Rails over the SRAM outline:** the cell rows start directly at the SRAM edge, so half the width (0.25 um) of their METAL1 supply rails lies over the SRAM outline. The SRAM has no METAL1 there: no rail touches an SRAM shape, the smallest distance of a cell shape to the inner blocked area is 16.95 um, and no two SRAMs overlap (`sram_outline_check.txt`). ICV DRC is clean.
- **Clock cells changed by hand:** after routing, four clock inverters were replaced with `ecoChangeCell` by the same function in another size: `CTS_ccl_a_inv_00122` INVX20 to INVX16, `CTS_cdb_inv_01642` INVX16 to INVX20, `u_dp/CTS_ccl_a_inv_00493` INVX16 to INVX12, `u_dp/CTS_ccl_a_inv_00409` INVX12 to INVX16. They drive 40, 19, 40 and 40 flip-flops, no SRAM and no clock gate; nets and loads are unchanged. Routing, extraction, timing and all checks were run again afterwards. TA #1001682 allows this for clock buffers and #995132 for equivalent cells; that it also covers clock inverters is our reading.
- Other clock cells: the clock buffer of two inverting cells (CLKINVX4, then NOR2X4 with both inputs tied) in front of each SRAM is inserted with Innovus commands before clock tree synthesis (TA #999236, #1000298). The optimiser itself resized 105 clock cells within their family and added 20 (1,165 cells after clock tree synthesis, 1,185 at the end, `clkcheck.txt`).
- Hand edits on data cells, all with Innovus ECO commands. This list is from the submitted report:
  - before routing: repeaters on nine long SRAM address nets (28 INVX20 in pairs, two BUFX20); for LVS, one INVX1 behind the `QN` pin of `tmg_reg_1_` that drives one gate, and six data flip-flops with an open `QN` pin changed from DFFX1 to DFFQX1;
  - after the last post-route pass: one BUFX2 on a data net as a hold fix; six data flip-flops changed from DFF or DFFQ to the faster DFFHQ; two with an open `QN` pin changed from DFF to DFFQ for LVS; one buffer replaced by two inverters; 21 data cells resized; 20 with two equivalent inputs exchanged; 41 data cells and two flip-flops moved (largest 15.62 um; the flip-flops 1.84 and 5.06 um): 34 data cells by command, the other 7 and the two flip-flops most likely by the tool's placement legalization. The submitted report names only the 34 and the two flip-flops. The router added two antenna diodes on data nets.
  The steps are in `flow/v12/apr/edits/data_edits.txt`. The final netlist passed the equivalence check again.
- STA at CYCLE 2.900: setup +0.332, hold +0.010 ns, 0 violations. At 1.56 ns without uncertainty: worst setup +0.002 ns in Innovus with crosstalk (+0.0016 before rounding) and in PrimeTime. At 1.55 ns setup fails by 0.009 ns, at 1.54 ns by 0.019 ns. Smallest SRAM low pulse in the simulation SDF 0.919 ns, limit 0.895 (`signoff.txt`, `sta_second_reading.txt`).
- Physical: Innovus DRC, connectivity and antenna 0; ICV DRC clean; ICV LVS raw FAIL on the SRAM black-box ports only, 0 unmatched instances and nets (`lvs.txt`).
- Formality, DC netlist against layout: 19,518 pass, 0 fail.
- Post-layout simulation: PAT0-5 at 10 ps and 1 ps, 12/12 PASS, 0 timing violations (`sims.txt`). From the packed archive: `accept_tar.txt`. All with the course testbench version 3.
- RTL regression with our own test bench: 4,314 runs, 0 failures, 1,324 different images, 1,180 runs with gaps in the input (`rtl_regression.txt`). The report counts the 1,293 images run at 32 seams besides PAT2 and PAT5.
- Reset and unknown start values: 2,704 reset runs, 0 failures (RTL). Final layout netlist with unknown values forced into the retry registers: 39/39 PASS; 45/45 reset runs PASS at 1.56 ns; 19 images with an extra check for late unknown values PASS (`margins.txt`).
- ADFP: synthesis from the packed RTL gives the same netlist; the restored database gives the same netlist, SDF, timing and checks; 14 files were generated again there and packed; 45 checks PASS, 30 simulations, 0 timing violations. The result was read on the ADFP screen. After this check only the report PDF in the archive was replaced; the other 68 files are byte-equal. `package_check.txt` is the same check run at home before.
- Rule check: `rule_check.md` (working notes, points marked open there were closed later), final verdict `rule_check_final.md`.
- The report text is in `docs/report/v12`, with the author line removed; the submitted PDF has it.

## Known open points
- Thin margins: worst setup +0.002 ns at 1.56 ns. In a period sweep with one image 1.556 ns still passes, 1.554 ns has setup violations, and from 1.552 ns down there is no correct output (`period_sweep.txt`). The slowest SRAM output comes after [lib value] ns, 40 ps before the end of the period.
- The raw LVS result is FAIL as described above, the same kind as in v6.
- The start-up from unknown values depends on the netlist, so each new layout needs the 39 runs again.
- The clock cells resized or added by the optimiser and the hand swap of inverters are allowed by our reading of the TA answers; no answer names exactly these cases.
- The hidden image PAT7 cannot be measured. On 149 real photos the mean is 31,799 cycles against 48,156 for v6 (RTL).
