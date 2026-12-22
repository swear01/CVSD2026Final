# v7 package: how to build it

Nothing here uploads or submits. Run on host2, where the runs are. `W` = this worktree, `S=/var/tmp/v7`, `<syn>` and `<apr>` = the chosen run tags, work directory `/var/tmp/v7pack/final`.

```bash
W=$HOME/.agent-worktrees/cvsd-final-sce-d4fb82/v7-mim; S=/var/tmp/v7; F=/var/tmp/v7pack/final; mkdir -p $F/rtl $F/gate
# 0. before the final synthesis: single RTL file and a syn.tcl in the TA form (knobs = those of the winning run, from its DONE file)
python3 -I $W/v7/flow_pack/mkrtl.py $F/rtl/SCE.v
python3 -I $W/v7/flow_pack/syn/mksyn.py $F/syn/02_SYN 1.9 HIER=1 QUICK=1 UNC=0.1      # then: dc_shell -f syn.tcl in that directory
# 1. simulations of exactly the packed files (the packer compares hashes)
cp $F/syn/02_SYN/Netlist/SCE_syn.{v,sdf} $F/gate/
bash $W/v7/apr/sim.sh rtl  $F/rtl  10.0 10ps $F/sim_rtl  0 1 2 3 4 5
bash $W/v7/apr/sim.sh gate $F/gate <gate period> 10ps $F/sim_gate 0 1 2 3 4 5        # post 10ps and 1ps come from run_sign.sh
# 2. every number of the report
I="--run $S/apr/<apr> --syn $F/syn/02_SYN --sign $S/sign/<apr> --sim $F/sim_rtl --sim $F/sim_gate --sim $S/sign/<apr>/sim/10ps --sim $S/sign/<apr>/sim/1ps"
python3 -I $W/v7/flow_pack/mkfacts.py --out $F/facts $I --set FmPass=... --set FmFail=... --set ImgCount=... --set HsPass=... --set CycIn=... --set CycOut=... --set CycScan=... --set CycBt=... --set CycJoin=...
# 3. report PDF (needs pdflatex; host1 and host2), figures as in v6: full_chip, sram_zoom, drc_result, lvs_result
bash $W/v7/flow_pack/report/build.sh $F/facts <figure directory> $F/report
# 4. both archives. Stops at the first failed check; --dry lists all of them and marks the archives DRYRUN
python3 -I $W/v7/flow_pack/pack7.py $I --rtl $F/rtl/SCE.v --pdf $F/report/team055_report.pdf --out $F/pkg [--nsram 32]
# 5. bundle for the ADFP confirmation, see adfp/PLAN.md
bash $W/v7/flow_pack/adfp/mkbundle.sh $F/pkg $F/syn/02_SYN $F/adfp
```

`mksyn.py` was checked with the knobs of s19h: netlist, SDF and SDC are identical to the backend's run (2 cores instead of 3). Retimed runs were not compared; compare the netlist after the rerun, before the layout is reused.

## Where every number comes from
| Value | Used in | Source | By hand? |
|---|---|---|---|
| Clock period RTL, gate, post | design.spec, report | `` `define PERIOD`` in the testbench copy of the simulation | no |
| Cycles, total time (PAT2 + PAT5) | design.spec, report | `Sim. Cycle` in the simulation logs | no |
| Simulation yes/no | design.spec | all six patterns `PASS!` and no `Timing violation`, else the packer stops | no |
| APR area, width, height | design.spec, report | `Total area of Chip` in `summaryReport.rpt`, compared with DIEAREA in the DEF | no |
| DRC violations `0` | design.spec | fixed text; the packer stops unless Innovus DRC and ICV DRC are clean | no |
| LVS `pass` | design.spec | fixed text; the packer stops unless connectivity and DRC reports are clean and ICV differs only at SRAM ports | no |
| Setup, hold, density, cells, rows, macro and cell area, clock-gating cells | report | postRoute summaries, `summaryReport.rpt`, netlists, DEF | no |
| DC and APR CYCLE | report | `SCE_dc.sdc`, SDC inside the saved database | no |
| Formality counts (FmPass, FmFail) | report | Formality log | **yes** |
| Number of extra test images (ImgCount), handshake cases (HsPass) | report | verification session | **yes** |
| Cycle split (CycIn, CycOut, CycScan, CycBt, CycJoin) | report | RTL measurement by the main session (`/var/tmp/v7/STATUS.md`); changes with every RTL change | **yes** |
| Numbers of v6 and older versions, SRAM library limits | report | the submitted v6 report | fixed text |
| Knobs in `syn.tcl`, version number `--ver` | package | typed on the command line; compare the knobs with the DONE file of the run | **yes** |

If the architecture changes (window size, number of macros, split row), the text of `report/team055_report.tex` must change too, not only the numbers.

## Synthesis recipe of the v7.1 candidate (netlist md5 c5d2ad69, layout v71a2)
`python3 syn/mksyn.py OUT 2.30 UNC=0.40 BLKGRP=1 ICGE=0.35 CORES=3` : syn.tcl and SDC identical to the backend run v71b_2.30u0.40i0.35 (checked 12/23 03:06).
Repeated in the TA form with 3 cores: netlist identical to that md5 except comment and date lines; area, slack, SDF and SDC same.
Repeated from the packed `SCE.v` (without the DBG blocks) with 2 cores: the same netlist again. The number of cores and the removed debug blocks do not change it (12/23 05:10).

### Candidate package of any layout
On host2, once the backend has put a signed-off layout into `/var/tmp/v7/keep/<name>` (and the equivalence check into `<name>_fm`):

    CRIT='At $1.60\,\text{ns}$ ...' bash cand.sh /var/tmp/v7/keep/<name> /var/tmp/v7pack/<name>_work

It checks the checksums and that netlist, gate simulation and equivalence check belong together, clears stale check markers from the database, takes the pictures, builds report and archives, runs all checks of `pack7.py`, then all 18 simulations from the unpacked archive and the reset monitor. `CRIT` is the report's sentence on the critical paths: look at `apr/out/final.tsv` of the layout first.

Clock gate and clock text: set `DUTY` to the `apr.out` of the layout and of every layout it was branched from, back to the clock tree synthesis. `clkcheck.py` reads the clock tree from the final netlist and decides which of three kinds it is; the "Clock tree" paragraph of the report follows from that:

| Kind | Condition for a package |
|---|---|
| none: no clock cell changed by hand | `PASS` for "no clock cell changed by hand" in `sign/SUMMARY.txt` |
| pair: two inverters in series per SRAM clock pin | every SRAM has its own pair that drives nothing else, cells as inserted, no clock cell without a load, and `PASS` for the clock pair check in `sign/SUMMARY.txt` |
| swap: `ecoChangeCell` or re-tapped flip-flops | never, until a TA clears swaps |

The saved database must also have both target slacks of `setOptMode` at 0 (#991015). A layout that misses a gate can only be built with `TRIAL="reason"`; its package gets `NOT_FOR_SUBMISSION.txt` and `submit/prep.sh` refuses it.
