# flow/v7: how v27.1 was made

Historical scripts with the original absolute paths; they do not run from here without editing.

| Directory | Contents |
|---|---|
| `rtl/`, `SPEC.md` | split RTL sources and the architecture |
| `syn/` | the synthesis run of this netlist (`go.sh` has the settings) |
| `apr/`, `apr/parent/` | the layout run v71p_70, and the run v71i_70 up to clock tree synthesis (only files that differ) |
| `sign/` | DRC, LVS, Formality, simulation and clock checks |
| `pack/` | report numbers, archives and the package check on ADFP (report source: `docs/report/v7/`) |
| `tb/`, `model/` | test bench, regression, C++ golden model |

Left out on purpose: SRAM and process files, test photos, logs, layout databases.
