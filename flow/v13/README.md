# flow/v13: how v27.7 was made

Historical scripts with the original absolute paths; they do not run from here without editing.

| Directory | Contents |
|---|---|
| `rtl/` | the five RTL source files (v7.4 with the earlier join); only `top.v` differs from v12; `flow/v10/mkrtl.py` joins them to `01_RTL/SCE.v` |
| `syn/` | synthesis files that differ from `flow/v10/syn` and `flow/v7/syn`: `syn.tcl` is the one of v12 with 0.399 instead of 0.400 as uncertainty during compile |
| `apr/` | the last step, export of the layout v74_Aq_72f56 after the hand edits. Only files that differ from v12, v11, v10 and v7. `sram_slots.txt` is the position of each SRAM (`MACMAP`); the start scripts do not name it, although the run used it. `full_run/` has the start script of v74_Aq_72t56, the complete run from floorplan to post-route that it starts from |
| `apr/edits/` | hand edits after routing in the order they were made: `all_edits.txt` (Innovus commands from the logs), `clock_swaps.txt` and `clock_swap.tcl` (four clock inverters) |

Test bench changes are in `flow/v10/ver`; sign-off, packaging and model in `flow/v7/` (the packaging tools had small changes for the clock swaps and the new report).

Left out on purpose: SRAM and process files, test photos, logs, layout databases.
