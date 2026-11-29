# SCE303: gate-level / post-layout simulation and submission checklist

## Running a simulation

`tools/sce303/postsim.sh` runs the TA flow (`03_run` / `05_run`) locally with VCS on host4 or host3.

```
PERIOD=1.780 tools/sce303/postsim.sh gate <SCE_syn.v> <SCE_syn.sdf> PAT0 PAT1 PAT2 PAT3 PAT4 PAT5
PERIOD=1.780 tools/sce303/postsim.sh post <SCE_pr.v>  <SCE_pr.sdf>  PAT0 PAT1 PAT2 PAT3 PAT4 PAT5
```

- The netlist and SDF are arguments, and both are copied under the names the TA testbench expects. The testbench reads `../03_GATE/SCE_syn.sdf` or `../05_POST/SCE_pr.sdf` and annotates `u_SCE`.
- It uses the TA `testbench.sv`, PATTERN files, `gate_sim.f` / `post_sim.f` and the vendor `sram_1024x8_t13.v`. Every output word is compared with the golden image. The run copy changes three things:
  - `` `define PERIOD `` is set from `PERIOD`.
  - `` `timescale `` is set from `TSC`. The default is the TA value, `1ns/10ps`.
  - In the `.f` file, the library path changes from ADFP `/path/to/share/...` to the local copy, `+fsdbon` is dropped, and the SRAM line in the editable bottom section is uncommented.
  - Each change is recorded in `<run>/03_GATE|05_POST/*.f.diff`.
- Setting `SRAMS="1024 8192"` also enables the 8192x8 model.
- `OUT=<dir>` picks the run directory. The default is a fresh `mktemp` directory. The repo tree is never written.
- Preflight checks:
  - It refuses a `PERIOD` whose half period is not exact at the testbench precision. For example, 1.792 at 10 ps would really simulate a 1.80 ns clock.
  - It lists netlist cells that have no simulation model in `unmodeled.txt`. ANTENNA and filler cells have no model, so the TA flow would fail to elaborate them. Leave them out with `saveNetlist -excludeCellInst {FILL* ANTENNA}`.
- Output is `summary.txt`, with one row per pattern:
  - PASS/FAIL banner, `Sim. Cycle`, `Total Time`
  - All timing violations, and those after the 11-cycle reset window. Spec p.27 lets violations caused by reset in the first 10 cycles be ignored.
  - SDF IOPATH and timing-check annotation percentages
  - The number of unannotated async RN/SN checks. Innovus RECREM against the model's `$setuphold(CK,RN)` leaves these unannotated, and the flop goes X at reset release (see `NOTES.md`).
- Full logs are in `gate_PATn.log` / `post_PATn.log`, filtered by `filt.awk`. The filter keeps the first 200 violation lines and the first 2 lines of each warning id, and counts everything.
- Per-pattern `sdfAnnotateInfo_PATn` lists every unannotated check.
- The exit status is 0 only if every listed pattern passes with 0 violations after reset.

Swapping in the SCE290 netlist and the SCE295 APR output:

```
PERIOD=1.780 tools/sce303/postsim.sh gate <SCE290 run>/02_SYN/Netlist/SCE_syn.v <SCE290 run>/02_SYN/Netlist/SCE_syn.sdf PAT0 PAT1 PAT2 PAT3 PAT4 PAT5
PERIOD=1.780 tools/sce303/postsim.sh post <SCE295 run>/SCE_pr.v <SCE295 run>/SCE_pr.sdf PAT0 PAT1 PAT2 PAT3 PAT4 PAT5
```

The hidden patterns PAT6 and PAT7 use IMG02, which is not in the TA package, so they cannot be run.

## Timing conventions (spec p.25-27, p.36, `reports/design.spec`)

- **Clock period.** The testbench default is `PERIOD 10.0`. `design.spec` asks for the RTL, GATE and POST clock periods and total simulation times. The TA example fills in 10 ns. `Total Time` is `PERIOD x Sim. Cycle`, and the scored Time is the PAT2 + PAT5 + PAT7 sum. Run gate and post simulation at the declared period, 1.780, which is also the APR SDC period. Write 1.780 in all three `design.spec` period fields.
  - 1.780 / 2 = 0.890 is exact at 10 ps.
  - 1.792 and 1.85 are not exact. They simulate 1.80 and 1.86.
- **Duty-cycle margin.** At 1.780 ns, the SRAM model's `$width(negedge CLK)` limit of 0.887 ns leaves only 3 ps of low-pulse margin with an ideal 50 % clock. Clock-tree duty distortion after CTS shows up directly as SRAM `$width` violations in post-sim. SCE42 had 28 SRAMs at 0.768-0.78 ns and 203,696 violations.
- **Corner.** The TA `.f` files pass `+maxdelays`, so the simulation takes the max field of every SDF triple.
  - Gate: TA `syn.tcl` writes `write_sdf -version 2.1 -context verilog -load_delay cell`. It covers only the `slow` library with wire load `tsmc13_wl10`, the worst-case corner.
  - Post: Innovus `write_sdf -max_view av_max -min_view av_min`. `av_max` is slow.lib plus the SRAM slow lib, and `av_min` is fast.lib. With `+maxdelays`, post-sim runs at the slow corner. Fast-corner hold is covered only by the Innovus `SCE_postRoute_hold.summary`, not by simulation.
  - Keep that `write_sdf` form. A single-view SDF would also simulate at slow, but it would differ from the files the TA expects.

## Submission checklist (spec p.30-34)

The ADFP folder is `teamID_final/`, packed as `cvsd_hw_teamID_final_vk.tar.gz` in `/path/to/share/home/$account/` of the first team member. The p.30 tree is shown below. The p.31 text says "04_APR/timingReports/" and "04_APR/"; follow the p.30 tree, which puts the reports in `04_APR/Report/`.

| Path | Source / note |
|---|---|
| `01_RTL/SCE.v` (+ other Verilog), `01_RTL/rtl_sim.f` | Must list every Verilog file. Bottom section only. |
| `02_SYN/SCE_syn.area`, `SCE_syn.timing_min`, `SCE_syn.timing_max` | TA `syn.tcl` writes them to `02_SYN/Report/`. Copy them up one level. |
| `03_GATE/SCE_syn.v`, `SCE_syn.sdf`, `gate_sim.f` | Uncomment the SRAM line in the bottom of `gate_sim.f`. |
| `04_APR/final`, `04_APR/final.dat` | `saveDesign final` |
| `04_APR/Report/summaryReport.rpt` | `summaryReport` (Shift+Q) |
| `04_APR/Report/SCE_postRoute.summary`, `SCE_postRoute_hold.summary` | `timeDesign -postRoute [-hold] -prefix SCE_postRoute` |
| `04_APR/Report/SCE.geom.rpt`, `SCE.conn.rpt`, `SCE.antenna.rpt` | `verify_drc`, `verifyConnectivity -type all`, `verifyProcessAntenna` |
| `04_APR/SCE.gds` | `streamOut`, merged with the std-cell and SRAM GDS |
| `05_POST/SCE_pr.v`, `SCE_pr.sdf`, `post_sim.f` | `saveNetlist -excludeCellInst {FILL* ANTENNA}`, `write_sdf -max_view av_max -min_view av_min`. Uncomment the SRAM line in `post_sim.f`. |
| `reports/design.spec` | Team number, periods, PAT2+PAT5 total times, APR area, DRC count, LVS status |

NTU COOL takes `teamID_final_vk.tar.gz`, which holds `01_RTL/` (same files) and `reports/design.spec` plus `teamID_report.pdf`. The ADFP and COOL contents must match.

APR requirements to confirm in the reports:
- Only the macro layout is needed.
- Core ring: VDD and VSS, 2 µm each.
- At least one vertical stripe set, 2 µm.
- Follow-pin rails.
- Core filler.
- GDS streamed out.
- DRC, LVS and antenna clean.
- Setup and hold slack ≥ 0.
- Gate and post-sim with 0 timing violations after reset.
- At most 2,500,000 cycles per pattern.

The current status of the submission candidate is in `tools/sce303/STATUS.md`.
