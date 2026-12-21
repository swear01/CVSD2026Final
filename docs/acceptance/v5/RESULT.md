# v5 (v25.1) result, 2026-12-22

- RTL sha256 eb2e34d5… (branch `v5-handshake`). Change against v4: input words and all their side effects need `i_in_valid && o_in_ready`; `icenG`/`pcen_r` are also set by `i_rst`, so SRAM WEN is 1 after the first reset edge.
- Synthesis: `r33` (clean DC run, setup uncertainty 0.33 during compile, restored to 0.1): setup +0.00, hold +0.07 at 1.90 ns.
- Layout: **not re-placed**. About 20 fresh placements of v5 netlists did not close (180-241 violating endpoints at 1.600 ns). The same RTL change was applied with Innovus ECO commands to the final v4 database (`g7_97` -> `h5_97`, `flow/v5/eco9_v5.tcl`): 8 cells added, 1 hold buffer removed, no clock cell or net touched. TA basis: #999360 (incremental APR), #989675 and #995132 (Innovus ECO commands).
- Known limit: the r33 netlist and the layout are not register-by-register equivalent (Formality: 8,543 pass, 2,219 fail, retimed differently). Five other v5 synthesis runs were further away (2,469-4,378 fails). The layout is checked against the v4 netlist plus the exact RTL change (`v5ref2.v`): 10,920 pass, 0 fail. RTL against a retimed netlist never verifies fully here: 1,559 fails for r33, 1,890 for the layout (same failing list as v4 RTL against the v4 netlist).
- Die 2,677,466.878 um^2, 90,026 cycles, 1.600 ns: AT 3.85667e11, equal to v3 and v4.
- TA STA 2.90: setup +0.200, hold +0.003. ICV DRC clean, LVS raw FAIL on SRAM black-box ports only, SRAM overlap 0, clock audit 0 differences: `signoff.txt`.
- `sims.txt`: PAT0-5 post at 1 ps and 10 ps, 12/12; early-valid post (reset 2/3/5 cycles x valid 0/1/2/held), 12/12. One timing message per post sim, before the first reset edge (2.8 ns). `accept_tar.txt`: PAT0-5 RTL/GATE/POST from the packed tar.
- `adversarial.tsv`: 13/13 post and 13/13 RTL.
- SRAM pins during reset (`smrst.sh`, post, PAT0): WEN and address are X up to the first reset edge; from the next edge WEN=1 on all 28 macros.
