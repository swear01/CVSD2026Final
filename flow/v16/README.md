# flow/v16: how v27.10 was made

Historical scripts with the original absolute paths; they do not run from here without editing.

| Directory | Contents |
|---|---|
| `apr/` | the last step, export of the layout v81_Uz_150f54 after the hand edits. Only files that differ from v15, v14, v13, v12, v11, v10 and v7. The files `band*.tcl` belong to an idea that this layout does not use (`BAND=0`). `sram_slots.txt` is the position of each SRAM (`MACMAP`), the same as in v14 and v15. `full_run/` has the start script and settings of `U_n2`, the complete run from floorplan to post-route that it starts from |
| `apr/edits/` | `all_edits.txt`: placement and edit commands of that run and all hand edits after routing, in order, from the Innovus logs. `clock_swaps.txt`: the six clock inverters swapped by hand, with the reason |

RTL, synthesis and test bench are those of v15: `flow/v15/rtl`, `flow/v15/syn`, `flow/v15/ver`.

Sign-off, packaging and the C++ model are in `flow/v7/` (the packaging tools had small changes for the clock swaps and the new report).

Left out on purpose: SRAM and process files, test photos, logs, layout databases.
