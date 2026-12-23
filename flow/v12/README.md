# flow/v12: how v27.6 was made

Historical scripts with the original absolute paths; they do not run from here without editing.

| Directory | Contents |
|---|---|
| `rtl/` | the five RTL source files (v7.4); `flow/v10/mkrtl.py` joins them to `01_RTL/SCE.v` |
| `syn/` | synthesis files that differ from `flow/v10/syn` and `flow/v7/syn`: `syn.tcl` has two more path groups during compile, removed before the reports |
| `apr/` | the last step, export of the layout v74_A_72f56b after the hand edits. Only files that differ from v11, v10 and v7. `full_run/` has the start script and `finish.tcl` of v74_A_72t56, the complete run from floorplan to post-route that it starts from |
| `apr/edits/` | hand edits after routing in the order they were made: `data_edits.txt` (data cells), `clock_swaps.txt` and `clock_swap.tcl` (four clock inverters). The scripts that turn `data_edits.txt` into Innovus commands are not included |

Test bench changes are in `flow/v10/ver`; sign-off, packaging and model in `flow/v7/` (the packaging tools had small changes for the clock swaps and the new report).

Left out on purpose: SRAM and process files, test photos, logs, layout databases.
