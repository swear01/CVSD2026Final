# v8 (v27.2, design v7.1) result

| Item | Value |
|---|---|
| Period, cycles, die | 1.64 ns, 60,819 (PAT2 29,538 + PAT5 31,281), 3,462,062.304 um^2 (2304.6 x 1502.24 um, 144 rows) |
| AT for PAT2 + PAT5 | 3.45317e11, -10.46 % against v6 (3.85667e11) |
| Submitted | 2026-12-23 06:29, ADFP and COOL attempt 6; hashes at the end of `accept_tar.txt` |

- RTL: `01_RTL/SCE.v` is made from the five files in `flow/v7/rtl` (commit be030e1e of the working branch) by `flow/v7/pack/mkrtl.py`, which removes the debug blocks. Checked: same bytes.
- Synthesis: CYCLE 2.30, uncertainty 0.40 during compile and 0.1 in the reports: setup +0.29, hold +0.07 ns. Same netlist as v27.1, `flow/v7/syn`.
- Layout: `flow/v8/apr`. Before clock tree synthesis one buffer of two inverting cells in series (CLKINVX4, then NOR2X6 with both inputs tied) is inserted per SRAM clock pin with Innovus commands, allowed by the TA in #999236 and #1000298. No clock cell was changed by hand after clock tree synthesis; the optimiser itself resized 215 of 1,201 clock cells within their family, which we read as allowed by #989258 (`clkcheck.txt`).
- STA at CYCLE 2.900: setup +0.308, hold +0.010 ns, 0 violations. At 1.64 ns (PrimeTime, no uncertainty): worst setup +0.022 ns. SRAM low pulse in the simulation SDF 0.934 ns, limit 0.895 (`signoff.txt`). The block "G FINAL" in `signoff.txt` was measured at 1.600 ns, which fails by 0.018 ns.
- Physical: Innovus DRC, connectivity and antenna 0; ICV DRC clean; ICV LVS raw FAIL on the SRAM black-box ports only, 0 unmatched instances and nets (`lvs.txt`).
- Formality, DC netlist against layout: 20,601 pass, 0 fail.
- Post-layout simulation: PAT0-5 at 10 ps and 1 ps, 12/12 PASS, 0 timing violations (`sims.txt`). From the packed archive: `accept_tar.txt`.
- RTL regression: 3,528 runs, 0 failures, 778 different images (this count includes PAT2 and PAT5; the report says 776 extra images), 1,165 runs with gaps in the input (`rtl_regression.txt`).
- Reset and unknown start values: 1,818 runs cut off by a reset at chosen states, each followed by a complete run, 0 failures (RTL). Final layout netlist with unknown values forced into the retry registers: 39/39 PASS.
- ADFP: synthesis from the packed RTL gives the same netlist; the restored database gives the same netlist, SDF, timing and checks; 14 files were generated again there and packed; 24/24 simulations of the final archive, 0 timing violations. The result was read on the ADFP screen. `package_check.txt` is the same check run at home before.
- `SCE.gds` from ADFP has the same cells, shapes and labels as our copy in another order.
- Rule check: `rule_check.md`, final verdict `rule_check_final.md`.
- The report text is in `docs/report/v8`, with the author line removed; the submitted PDF has it.

## Known open points
- No RTL against DC netlist equivalence result is included here; that step is covered by simulation.
- The raw LVS result is FAIL as described above, the same kind as in v6.
- Hold fixing put 13 delay cells into the `i_in_data` paths. That and the resized clock cells are allowed by our reading of #989258; no TA answer names them.
- Two students' questions had no TA answer at 04:25 on 12/23: Q198 (delay cells on input paths) and Q199 (constants chosen by cycle counts of public patterns).
- The hidden image PAT7 cannot be measured. On 149 real photos the mean is 32,558 cycles against 48,156 for v6 (RTL).
