# flow/v10: how v27.4 was made

Historical scripts with the original absolute paths; they do not run from here without editing.

| Directory | Contents |
|---|---|
| `rtl/`, `mkrtl.py` | the five RTL source files (v7.3) and the script that joins them to `01_RTL/SCE.v` |
| `syn/` | synthesis files that differ from `flow/v7/syn` |
| `apr/` | the layout run gu_s72f58, last step of a chain that starts from gu_s72. `edits/` has the hand edits (Innovus ECO commands) in the order they were made |
| `ver/` | test bench files changed since v27.3; the others are in `flow/v9/ver` and `flow/v7/tb/ver` |

Sign-off, packaging and model are those of `flow/v7/` (the packaging tools had small text changes for the new report).

Left out on purpose: SRAM and process files, test photos, logs, layout databases.
