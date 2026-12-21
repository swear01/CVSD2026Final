# v4 (v24.1) result, 2026-12-21

- RTL variant b (sha256 87ff0895…), DC netlist `bu31c35`, draw 8705 97 rows, ECO rounds g1 → g3 → g4 → g5 → g7 (`flow/v4/eco8_v4.tcl`).
- Packages: host2 `/var/tmp/v4/final_v4` (read-only). ADFP f68795b3…, COOL 69be467b….
- Die 2,677,466.878 um^2, 90,026 cycles, 1.600 ns: AT 3.85667e11, equal to v3.
- Guide STA @1.600: r2r 0.000, tbout +0.001, icgE +0.044, sramin +0.012, low 0.918. TA STA 2.90: setup +0.201, hold +0.003.
- `signoff.txt`: ICV DRC clean, LVS SRAM-only, LEC 10,920/0, clock audit 0 undeclared differences. `sims.txt`: PAT0-5 RTL/GATE/POST from the packed tar plus 1 ps and 10 ps post sims.
- The two timing-check messages per post sim are at t = 2.8 ns (reset assertion).
- `adversarial.tsv`: 13/13 post and RTL. The first run failed because `tb_adv.sv` hard-codes the v23.1 SDF path; `flow/v4/adv.sh` now rewrites it. The v23.2 (v3) adversarial run used that wrong SDF.
