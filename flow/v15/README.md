# flow/v15: how v27.9 was made

Historical scripts with the original absolute paths; they do not run from here without editing.

| Directory | Contents |
|---|---|
| `rtl/` | the five RTL source files; `flow/v10/mkrtl.py` joins them to `01_RTL/SCE.v` |
| `syn/` | synthesis files that differ from the earlier versions. The script is that of v12 (setup uncertainty 0.400 during compile), only written with one digit more |
| `apr/` | the last step, export of the layout v80c_Uz_150f56 after the hand edits. Only files that differ from v14, v13, v12, v11, v10 and v7. The files `band*.tcl` belong to an idea that this layout does not use (`BAND=0`). `sram_slots.txt` is the position of each SRAM (`MACMAP`), the same as in v14. `full_run/` has the start script and settings of `U_n2`, the complete run from floorplan to post-route that it starts from |
| `apr/edits/` | `all_edits.txt`: placement and edit commands of that run and all hand edits after routing, in order, from the Innovus logs. `clock_swaps.txt`: the clock inverter swapped by hand, with the reason |
| `ver/` | test bench files changed for the new architecture; the others are in `flow/v10/ver`, `flow/v9/ver` and `flow/v7/tb/ver`. The 24 directed test images are left out |

Sign-off, packaging and the C++ model are in `flow/v7/` (the packaging tools had small changes for the clock swaps and the new report).

Left out on purpose: SRAM and process files, test photos, logs, layout databases.
