# Working scripts of v7 to v15

Shared tools that stayed uncommitted in the working tree while v7 to v15 were made (23 December 2026). The files that produced one submitted version are in `flow/v7` to `flow/v15`; this folder only adds what is not there. Records, not a ready-to-run flow: the paths are those of our machines, and library files are not included.

| Folder | What it is |
|---|---|
| `syn/` | trial synthesis: `run_syn.sh` with `syn_v7.tcl`, a quick probe for one module, slack per block. The submitted netlists came from the `syn.tcl` of each version |
| `apr/` | start of a layout (`run_apr.sh`), sign-off (`run_sign.sh`), the whole chain (`drop.sh`, `fb.sh`), equivalence checks (`fm_rtl.tcl`, `fmlay.sh`), SRAM read delay (`qarc.py`), SRAM low pulse (`sdf_low.py`), supply connectivity (`pg_check.py`), area by origin (`area.py`), two early SRAM placements (`ring31*.map`) |
| `xgate/` | does an unknown value leave the netlist after reset (`xgate.sh`), and the late-X margin at each flip-flop (`xmargin.sh`). Newer `common.sh` and `tb_img.sv` than in `flow/v7/tb`. The test images are not included |
| `model/` | C++ cycle models used to choose the windows (`arch2.cpp`, `cyc.cpp`) and the fuzz image generator (`fuzz2.cpp`) |
| `docs/RULES_V7.md` | rule list with the state of 23 December, 04:50, before v7 was submitted. Its open items were settled later: see `docs/acceptance/v7` to `v15` |
