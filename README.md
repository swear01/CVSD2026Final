# CVSD final project: Seam Carving Engine (SCE), team055

Hardware seam-carving engine for an 188x128 8-bit image (remove `i_seam_num` = 8..32 vertical seams with forward energy, stream the result out).
Flow: RTL -> Design Compiler synthesis -> Innovus place-and-route -> gate-level and post-layout simulation. TSMC 0.13 um; 32 `sram_1024x8_t13` macros (24 image, 5 pointer, 3 border).
Spec: `docs/materials/115-1_final.pdf`. Architecture: `flow/v7/SPEC.md` (written for v27.1; the later changes are described in `docs/report/v10`).

## Team

team055: [swear01](https://github.com/swear01) and [No-one-Here1111](https://github.com/No-one-Here1111).

## Final result: v27.4 (submission v10, 2026-12-23 09:32)

| Item | Value |
|---|---|
| Clock period (declared) | 1.58 ns |
| Cycles PAT2 + PAT5 | 59,648 (29,152 + 30,496) |
| Die area | 3,462,062.304 um^2 (144 standard-cell rows) |
| Score proxy AT = area x period x cycles | 3.26278e11 (v27.3: 3.33571e11; v27.2: 3.45317e11; v27.1: 3.62773e11; v26.1: 3.85667e11, -15.40 %). The hidden image PAT7 is not included |
| Checks passed | STA at APR CYCLE 2.900 (setup +0.307, hold +0.011 ns), RTL/gate/post simulation PAT0-5, post-layout also at 1 ps, Innovus and ICV DRC, Formality of the DC netlist against the layout (19,522 pass, 0 fail), full package check on ADFP |
| Not fully passed or open | Raw ICV LVS is FAIL on the SRAM black-box ports only. The slowest SRAM output is only 8 ps faster than the period. More in `docs/acceptance/v10/RESULT.md` |
| Submitted | ADFP `cvsd_hw_team055_final_v10.tar.gz`, sha256 `0b0afdbc3c743d6dc5197790d98065e92ac704ab37d2179e52b1cc55f39a497b`; COOL attempt 8 `team055_final_v10.tar.gz`, sha256 `651a53bc9a3b5caaaced0487aa67dfa61340994fa69eb76f1cf0810f8c1ce024` |

v27.4 replaces v27.3 (submission v9, 1.58 ns, 3,496,078.200 um^2, 60,388 cycles). RTL, synthesis and layout are new: fewer words are written back, which saves cycles, and both halves share one smaller store for the pixels of the row before, which saves area (2 + 2 rows less). Architecture since v27.1: the path costs are computed from the top and from the bottom at the same time, and each pass recomputes only the columns that the last seam can have changed.
Older versions: `docs/acceptance/` and the GitHub Releases.

## Directory guide

| Path | Contents |
|---|---|
| `00_TB` .. `05_POST`, `reports/`, `sram_*` | Submission files (testbench, RTL, synthesis reports, APR reports, design.spec, SRAM kits). The v27.4 package files plus the `*_run` and `99_clean` helpers; do not edit. |
| `V27.4_MANIFEST.sha256` | Checksums of all submission files. Line format `sha size label path`. Lines marked `v27.4*` are files that were generated again on the ADFP machine: same content, other date lines. Netlists, SDF, GDS, `final.dat` and the report PDF are neither in git nor in the release; they are in the submitted archives and our own backup. |
| `docs/` | `acceptance/` evidence per version; `report/` report sources; `materials/` course spec and starter kit; `LEDGER.md`, `NOTES.md`, `LEMMAS.md`, `goal/` cover the designs up to v26.1. |
| `flow/` | Scripts, not runnable as-is. v27.4 = `v7/` (split RTL sources, synthesis, sign-off, packaging, test bench, C++ model) with the current RTL, synthesis and layout run in `v10/`; `v4/` to `v6/` and the other directories are older, see `flow/README.md`. |
| `tools/` | General helpers for the older designs (golden model `tools/model/sce.py`, cycle model, lemma checks, sim and syn wrappers). |

Experiment runs, logs and older candidates were removed from this tree. Full history: tag `archive/pre-cleanup-1218`
(`git show archive/pre-cleanup-1218:<old path>`).

## Verify v27.4

```bash
# in the repository root: checks every tracked submission file
awk '$1 !~ /^#/ {print $1"  "$4}' V27.4_MANIFEST.sha256 | sha256sum -c --quiet --ignore-missing && echo ALL OK
```

Simulations need VCS, the TSMC libraries and the netlists and SDF from the archive. Run `01_run`, `03_run`, `05_run` in `01_RTL`, `03_GATE`, `05_POST`.
Expected cycles PAT0-5: 15,621, 18,856, 29,152, 18,425, 26,273, 30,496. Periods: RTL 10.0, gate 3.5, post 1.58 ns.
`00_TB/testbench.sv` is the course testbench version 3 (sha256 `28435f2a…`). All sign-off simulations of the submitted versions since v27.1 use it, with only `PERIOD` set to the tested period and, for the 1 ps runs, the timescale changed. Versions of this repository up to v27.3 had the first course file here, which changes `i_rst` exactly on the clock edge. The LEF in `sram_1024x8_t13/` is still the first course version; the layouts use version 3.

## More

Project wiki (history, techniques, pitfalls, TA rulings): https://github.com/swear01/cvsd-final-sce/wiki
