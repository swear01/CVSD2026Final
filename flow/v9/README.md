# flow/v9: how v27.3 was made

Historical scripts with the original absolute paths; they do not run from here without editing.

| Directory | Contents |
|---|---|
| `rtl/` | the five RTL source files (v7.2; `meet.v` is unchanged); `flow/v7/pack/mkrtl.py` joins them to `01_RTL/SCE.v` |
| `syn/` | synthesis files that differ from `flow/v7/syn` |
| `apr/` | the layout run gu_q74bmr: last step of a chain of runs that starts from gu_q74b; the settings are those of the final timing repair after routing. `rename/` is the later net rename |
| `ver/` | test bench files that are new or changed against `flow/v7/tb/ver` |

Sign-off, packaging and model are those of `flow/v7/` (the packaging tools had small text changes for the new report).

Left out on purpose: SRAM and process files, test photos, logs, layout databases.
