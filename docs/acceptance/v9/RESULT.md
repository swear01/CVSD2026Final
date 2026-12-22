# v9 (v27.3, design v7.2) result

| Item | Value |
|---|---|
| Period, cycles, die | 1.58 ns, 60,388 (PAT2 29,292 + PAT5 31,096), 3,496,078.200 um^2 (2304.6 x 1517 um, 148 rows) |
| AT for PAT2 + PAT5 | 3.33571e11, -13.51 % against v6 (3.85667e11) |
| Submitted | 2026-12-23 07:06, ADFP and COOL attempt 7; hashes at the end of `accept_tar.txt` |

- RTL: new, `01_RTL/SCE.v` is made from the five files in `flow/v9/rtl` by `flow/v7/pack/mkrtl.py`, which removes the debug blocks. Checked: same bytes. The five files are a frozen folder (05:59 on 12/23, checksums in `rtl_freeze.md`), not a commit of the working branch.
- Synthesis: CYCLE 2.30, uncertainty 0.40 during compile and 0.1 in the reports: setup +0.30, hold +0.07 ns. Repeated from the packed RTL: same netlist.
- Layout: `flow/v9/apr`, settings of the last repair run in `layout_settings.txt`. The clock buffer of two inverting cells (CLKINVX4, then NOR2X6 with both inputs tied) in front of each SRAM is inserted with Innovus commands before clock tree synthesis, as in v27.2 (TA #999236, #1000298). No clock cell was changed by hand after clock tree synthesis; the optimiser itself resized 104 clock cells within their family and added 12 (1,276 cells after clock tree synthesis, 1,288 at the end, `clkcheck.txt`).
- One data net inside `u_dp` was renamed in the finished database with the Innovus command `rename_obj`, because its name differed from another one only in upper and lower case. No cell or wire changed (`flow/v9/apr/rename`).
- STA at CYCLE 2.900: setup +0.297, hold +0.010 ns, 0 violations. At 1.58 ns without uncertainty: worst setup +0.011 ns in Innovus, +0.013 ns on register paths in PrimeTime. At 1.56 ns setup fails by 0.009 ns. Smallest SRAM low pulse in the simulation SDF 0.912 ns, limit 0.895 (`signoff.txt`).
- Physical: Innovus DRC, connectivity and antenna 0; ICV DRC clean; ICV LVS raw FAIL on the SRAM black-box ports only, 0 unmatched instances and nets (`lvs.txt`).
- Formality, DC netlist against layout: 20,564 pass, 0 fail.
- Post-layout simulation: PAT0-5 at 10 ps and 1 ps, 12/12 PASS, 0 timing violations (`sims.txt`). From the packed archive: `accept_tar.txt`.
- RTL regression: 3,998 runs, 0 failures, 1,042 different images, 1,195 runs with gaps in the input (`rtl_regression.txt`). The report counts the 1,026 images run at 32 seams besides PAT2 and PAT5.
- Reset and unknown start values: 2,704 reset runs, 0 failures (RTL). Final layout netlist with unknown values forced into the retry registers: 39/39 PASS.
- ADFP: synthesis from the packed RTL gives the same netlist; the restored database gives the same netlist, SDF, timing and checks; 14 files were generated again there and packed; 24/24 simulations of the final archive, 0 timing violations. The result was read on the ADFP screen. `package_check.txt` is the same check run at home before.
- `SCE.gds` from ADFP has the same cells, shapes and labels as our copy in another order.
- Rule check: `rule_check.md` (working notes, points marked OPEN there were closed later), final verdict `rule_check_final.md`.
- The report text is in `docs/report/v9`, with the author line removed; the submitted PDF has it.

## Known open points
- No RTL against DC netlist equivalence result is included here; that step is covered by simulation.
- The raw LVS result is FAIL as described above, the same kind as in v6.
- In the first pass, unknown values are written into the key memory and into the top byte of the border SRAMs. These keys are never used: with random values instead, results and cycles are the same. The start-up from unknown values depends on the netlist, so each new layout needs the 39 runs again.
- Test of the test bench: of 38 bugs put into the new RTL, 33 were found, 0 missed, 5 runs did not finish (`rtl_freeze.md`).
- Hold fixing put in 14 delay cells, 12 of them on `i_in_data`. These, the resized and added clock cells, the net rename and the database saved again after it are allowed by our reading of the TA answers; no answer names them.
- Q198 (delay cells on input paths), Q199 (constants chosen by cycle counts of public patterns) and Q200 had no TA answer at the time of submission.
- The hidden image PAT7 cannot be measured. On 149 real photos the mean is 32,389 cycles against 48,156 for v6 (RTL).
