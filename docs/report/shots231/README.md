# v23.1 submission staging + report shots (O3, 2026-12-18)

Source: `host2:/var/tmp/main_v231/team055_final_v23.1_1600.tar.gz`, sha256 `ee4508ec…c39b` (checked). Nothing uploaded.

## Packages — `host2:/var/tmp/pkg231/` (script `pack231.sh`, O1 v22.1 method)

| Package | sha256 | Contents |
|---|---|---|
| ADFP `cvsd_hw_team055_final_v1.tar.gz` | `8a3f4561c5b824038ba82df2f71cf28b52a951d89fdd86a2393bc1f930d36da2` | 66 files = v23.1 tar (67 files) file-for-file (sha256 each), minus `04_APR/Report/Q25_nooverlap.rpt`. `adfp.files.sha256` |
| COOL `team055_final_v1.tar.gz` | `a72c49eff2e26a620db4252f4f0f6626fd9dbce6442e1a763bd5020f19a0f0c9` | `01_RTL/SCE.v`, `01_RTL/rtl_sim.f`, `reports/design.spec`, identical to v23.1. `cool.files.sha256` |

**TODO:** `team055_final/reports/team055_report.pdf` is not in the COOL tar yet. Add it, then re-tar with the same command in `pack231.sh`.

Check: each tar was unpacked and every file's sha256 compared with the unpacked v23.1 source. The only difference is the dropped Q25 file. Tars use `--sort=name --owner=0 --group=0`, top directory `team055_final/`.

## Report shots

| File | What |
|---|---|
| `full_chip.png` | Innovus 25.10, v23.1 `04_APR/final` restored from the tar, full chip, all layers. Die 2016.18 × 1327.99 µm |
| `full_chip_placement.png` | Same view with routing and power hidden |
| `sram_zoom.png` | Zoom on the lower-left SRAM corner, same box as v22.1 |
| `drc_result.png` | ICV DRC on the tar `SCE.gds`: RESULTS CLEAN, 911 rules, 0 violations |
| `lvs_result.png` | ICV LVS, tar GDS vs `SCE_pr.v`, SRAM black box: top level 0 unmatched, 64,358 instances / 52,488 nets / 79 ports matched. Raw FAIL is SRAM black-box ports only (31/83) |

- The layout shots use the same script and angles as O1 v22.1 (`shot.tcl` is byte-identical). They ran on host2 in `/var/tmp/o3shot231`, with Innovus inside the docker-shell r10-virtuoso image under Xvfb.
- `box.txt` holds the die, SRAM and zoom coordinates.
- `drc_result.png` and `lvs_result.png` are rendered by `render_txt.py` from O1's v23.1 acceptance run (`exp/o1/FINAL_v231/ev/phy/`). That run's GDS sha `f2d58704…` equals the GDS in the package. The raw files are `icv_drc_summary.txt` and `icv_lvs_errors.txt`.
- These two are text renders, not ICV GUI captures.
