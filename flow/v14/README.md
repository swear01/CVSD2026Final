# flow/v14: how v27.8 was made

Historical scripts with the original absolute paths; they do not run from here without editing.

| Directory | Contents |
|---|---|
| `apr/` | the last step, export of the layout v74_Aq_142f56 after the hand edits. Only files that differ from v13, v12, v11, v10 and v7. `sram_slots.txt` is the position of each SRAM (`MACMAP`). `full_run/` has the start script and settings of `w142_q2`, the complete run from floorplan to post-route that it starts from |
| `apr/edits/` | `all_edits.txt`: placement and edit commands of that run and all hand edits after routing, in order, from the Innovus logs. `clock_swaps.txt`: the four clock inverters with the reason |

RTL and synthesis are those of v13: `flow/v13/rtl`, `flow/v13/syn`.

Test bench changes are in `flow/v10/ver`; sign-off, packaging and model in `flow/v7/` (the packaging tools had small changes for the clock swaps and the new report).

Left out on purpose: SRAM and process files, test photos, logs, layout databases.
