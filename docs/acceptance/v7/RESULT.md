# v7 (v27.1, design v7.1) result

| Item | Value |
|---|---|
| Period, cycles, die | 1.74 ns, 60,819 (PAT2 29,538 + PAT5 31,281), 3,428,046.408 um^2 (2304.6 x 1487.48 um, 140 rows) |
| AT for PAT2 + PAT5 | 3.62773e11, -5.94 % against v6 (3.85667e11) |
| Submitted | 2026-12-23 06:08, ADFP and COOL attempt 5; hashes at the end of `accept_tar.txt` |

- RTL: `01_RTL/SCE.v` is made from the five files in `flow/v7/rtl` (commit be030e1e of the working branch) by `flow/v7/pack/mkrtl.py`, which removes the debug blocks. Checked: same bytes.
- Synthesis: CYCLE 2.30, uncertainty 0.40 during compile and 0.1 in the reports: setup +0.29, hold +0.07 ns. `flow/v7/syn`.
- Layout: taken over from run v71i_70 after clock tree synthesis (`flow/v7/apr/parent`) and finished as v71p_70 (`flow/v7/apr`). No clock cell was changed by hand after clock tree synthesis: 1,182 cells, all the same (`clkcheck.txt`).
- STA at CYCLE 2.900: setup +0.142, hold +0.010 ns, 0 violations. At 1.74 ns without uncertainty: register to register +0.055, output +0.081, SRAM input +0.081, hold +0.110 ns, SRAM low pulse 0.901 ns (`signoff.txt`). 1.72 ns fails.
- Physical: Innovus DRC, connectivity and antenna 0; ICV DRC clean; ICV LVS raw FAIL on the SRAM black-box ports only, 0 unmatched instances and nets (`lvs.txt`).
- Formality, DC netlist against layout: 20,601 pass, 0 fail.
- Post-layout simulation: PAT0-5 at 10 ps and 1 ps, 12/12 PASS, 0 timing violations (`sims.txt`). From the packed archive: `accept_tar.txt`.
- RTL regression: 3,528 runs, 0 failures, 778 different images (this count includes PAT2 and PAT5; the report says 776 extra images), 1,165 runs with gaps in the input (`rtl_regression.txt`).
- Reset and unknown start values: 1,818 runs cut off by a reset at chosen states, each followed by a complete run, 0 failures (RTL). Final layout netlist with unknown values forced into 30 of 35 retry bits: 39/39 PASS.
- ADFP: synthesis from the packed RTL gives the same netlist; the restored database gives the same netlist, SDF, timing and checks; 14 files were generated again there and packed; 24/24 simulations of the final archive, 0 timing violations, 43 checks passed. The result was read on the ADFP screen. `package_check.txt` is the same check run at home before.
- Two files differ in form after the restore, not in content: `SCE.gds` (via numbers, layer of the two supply labels; DRC and LVS were run on this version too) and `summaryReport.rpt` (order of lists).
- Rule check: `rule_check.md`, final verdict `rule_check_final.md`.
- The report text is in `docs/report/v7`, with the author line removed; the submitted PDF has it.

## Known open points
- No RTL against DC netlist equivalence result is included here; that step is covered by simulation.
- The raw LVS result is FAIL as described above, the same kind as in v6.
- Clock cells may be resized by the tool itself under #989258 only by our reading; it did not happen in this layout. Hold fixing put 20 delay cells into the data paths, 18 of them on `i_in_data`; also allowed by our reading of #989258.
- Two students' questions had no TA answer at 04:25 on 12/23: Q198 (delay cells on input paths) and Q199 (constants chosen by cycle counts of public patterns).
- The hidden image PAT7 cannot be measured. On 149 real photos the mean is 32,558 cycles against 48,156 for v6 (RTL).
