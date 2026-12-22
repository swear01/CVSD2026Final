# v6 (v26.1) result, 2026-12-22

- RTL sha256 2ca5a06e…. Change against v5: the low bits of the three DP compares are decided one stage earlier (flags `lu/ru/rl`, all 24 lanes), and the high bits of the running minimum are selected by a 10-bit compare. Cycle counts unchanged.
- Synthesis: `h54yu30c40`, one DC session (setup uncertainty 0.30 during compile, restored to 0.1): setup +0.03, hold +0.07 at 1.90 ns.
- Layout: placed and routed from that netlist (seed 8740, 97 rows), then Innovus ECO rounds s1, s2, t2, t4, t5, t6 (`flow/v6/eco/steps`): 9 launch-side CLKINVX1 clock taps, 7 clock-inverter resizes, 20 data-cell upsizes, wider-spacing reroutes. TA basis for ECO: #989675, #995132.
- Die 2,677,466.878 um^2, 90,026 cycles, 1.600 ns: AT 3.85667e11, equal to v3, v4 and v5.
- Guide STA at 1.600 (uncertainty 0): r2r +0.003, SRAM inputs +0.030, ICG enable +0.011, SRAM low pulse 0.893 (minimum 0.887).
- TA STA 2.90: setup +0.298, hold +0.004. ICV DRC clean, LVS raw FAIL on SRAM black-box ports only, clock audit 0 undeclared differences: `signoff.txt`.
- Formality DC netlist vs layout: 11,051 pass, 0 fail. RTL vs DC netlist: 9,159 pass, 2,268 fail, 13 retiming guidance steps rejected; cause of every failing point not proven (`rtl_vs_dc_*.rpt`).
- RTL change: two-state SAT proof by an independent reviewer (`rtl_proof/`). With X inputs the minimum selection can differ from v5 inside the design; not shown to be reachable or visible at the outputs.
- `sims.txt`: PAT0-5 post at 1 ps and 10 ps, 12/12; early-valid with reset 2/3/5 cycles, RTL, gate and post, 36/36. RTL with a 1-cycle reset fails 3 of 4 cases (not required, A145). `accept_tar.txt`: 18/18 from the packed tar. `adversarial.tsv`: 13/13 post and 13/13 RTL.
- `min_pulse_width.txt`: native Innovus pulse-width and period checks clean at 2.900 ns. At 1.600 ns all 28 SRAMs are reported, because the 0.1 ns uncertainty is subtracted; without it the worst low pulse is about 4 ps above the minimum.
- Restoring the packed database and exporting again gives the same `SCE_pr.v` and `SCE_pr.sdf` (headers ignored).
- ADFP confirmation run: not done yet.
