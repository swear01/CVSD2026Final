# Report materials for team055_report.pdf (v22.1), collected by O1 on 2026-12-16

Facts only. No report prose; the user decides who writes the report.

| File | Content |
|---|---|
| `full_chip.png` | Innovus 25.10, restored v22.1 final DB, full chip, all layers (2420×1600) |
| `full_chip_placement.png` | Same, routing and power hidden: 28 SRAMs (4×7) + two std-cell channels (2420×1600) |
| `sram_zoom.png` | Zoom on the lower-left SRAM corner (G_PTR_0, G_IMG_0, G_IMG_2, std-cell channel, pins) (2400×1600) |
| `shot.tcl` | Script that made the pictures (`gui_dump_picture -width/-height`) |
| `drc_lvs.md` | DRC/LVS/antenna/connectivity/LEC table with sources |
| `icv_drc_summary.txt`, `icv_lvs_errors_head.txt`, `icv_lvs_results_excerpt.txt` | Raw ICV excerpts behind `drc_lvs.md` |
| `performance.md`, `performance.csv` | Period, PAT2/PAT5 cycles, area, AT for v20 → v22.1 |
| `architecture_outline.md` | One-page outline of the architecture and optimizations, with SCE.v line ranges and ledger lines |

How the screenshots were made: run on host2 from `/var/tmp/o1shot.sFlp` (copy of the tar's `04_APR`). Innovus runs in the `eda-container` container (the default r7 image has no Xvfb) under `Xvfb :77`. Command: `EDA_CONTAINER_IMAGE=… /path/to/tools/docker-shell /work/run.sh`. Pure `-no_gui` cannot dump pictures. The release tar was not modified.
