# CVSD final project: Seam Carving Engine (SCE), team055

Hardware seam-carving engine for an 188x128 8-bit image (remove `i_seam_num` = 8..32 vertical seams with forward energy, stream the result out).
Flow: RTL -> Design Compiler synthesis -> Innovus place-and-route -> gate-level and post-layout simulation. TSMC 0.13 um; 32 `sram_1024x8_t13` macros (24 image, 5 pointer, 3 border).
Spec: `docs/materials/115-1_final.pdf`. Architecture: `flow/v7/SPEC.md`.

## Team

team055: [swear01](https://github.com/swear01) and [No-one-Here1111](https://github.com/No-one-Here1111).

## Final result: v27.2 (submission v8, 2026-12-23 06:29)

| Item | Value |
|---|---|
| Clock period (declared) | 1.64 ns |
| Cycles PAT2 + PAT5 | 60,819 (29,538 + 31,281) |
| Die area | 3,462,062.304 um^2 (144 standard-cell rows) |
| Score proxy AT = area x period x cycles | 3.45317e11 (v27.1: 3.62773e11; v26.1: 3.85667e11, -10.46 %). The hidden image PAT7 is not included |
| Checks passed | STA at APR CYCLE 2.900 (setup +0.308, hold +0.010 ns), RTL/gate/post simulation PAT0-5, post-layout also at 1 ps, Innovus and ICV DRC, Formality of the DC netlist against the layout (20,601 pass, 0 fail), full package check on ADFP |
| Not fully passed or open | Raw ICV LVS is FAIL on the SRAM black-box ports only. More in `docs/acceptance/v8/RESULT.md` |
| Submitted | ADFP `cvsd_hw_team055_final_v8.tar.gz`, sha256 `e67cacf433104f57e34e81d1d777477724396addb2eeaf99605ab780ab9c40ca`; COOL attempt 6 `team055_final_v8.tar.gz`, sha256 `c498b92eed8aa7a3316240c80a51f8efedd72f25cca3f34bebbfe2abd42dafae` |

v27.2 replaces v27.1 (submission v7, 1.74 ns, 3,428,046.408 um^2). RTL, synthesis netlist and cycles are the same; the layout is new (2 more rows, shorter period, one clock buffer in front of each SRAM). Architecture, new since v27.1: the path costs are computed from the top and from the bottom at the same time, and each pass recomputes only the columns that the last seam can have changed.
Older versions: `docs/acceptance/` and the GitHub Releases.

## Directory guide

| Path | Contents |
|---|---|
| `00_TB` .. `05_POST`, `reports/`, `sram_*` | Submission files (testbench, RTL, synthesis reports, APR reports, design.spec, SRAM kits). The v27.2 package files plus the `*_run` and `99_clean` helpers; do not edit. |
| `V27.2_MANIFEST.sha256` | Checksums of all submission files. Line format `sha size label path`. Lines marked `v27.2*` are files that were generated again on the ADFP machine: same content, other date lines. Netlists, SDF, GDS, `final.dat` and the report PDF are neither in git nor in the release; they are in the submitted archives and our own backup. |
| `docs/` | `acceptance/` evidence per version; `report/` report sources; `materials/` course spec and starter kit; `LEDGER.md`, `NOTES.md`, `LEMMAS.md`, `goal/` cover the designs up to v26.1. |
| `flow/` | Scripts, not runnable as-is. v27.2 = `v7/` (split RTL sources, synthesis, sign-off, packaging, test bench, C++ model) with the layout run in `v8/`; `v4/` to `v6/` and the other directories are older, see `flow/README.md`. |
| `tools/` | General helpers for the older designs (golden model `tools/model/sce.py`, cycle model, lemma checks, sim and syn wrappers). |

Experiment runs, logs and older candidates were removed from this tree. Full history: tag `archive/pre-cleanup-1218`
(`git show archive/pre-cleanup-1218:<old path>`).

## Verify v27.2

```bash
# in the repository root: checks every tracked submission file
awk '$1 !~ /^#/ {print $1"  "$4}' V27.2_MANIFEST.sha256 | sha256sum -c --quiet --ignore-missing && echo ALL OK
```

Simulations need VCS, the TSMC libraries and the netlists and SDF from the archive. Run `01_run`, `03_run`, `05_run` in `01_RTL`, `03_GATE`, `05_POST`.
Expected cycles PAT0-5: 15,874, 19,111, 29,538, 18,762, 26,879, 31,281. Periods: RTL 10.0, gate 3.5, post 1.64 ns.
`00_TB/testbench.sv` and the LEF in `sram_1024x8_t13/` are the first course version; the results here were made with testbench and SRAM LEF version 3 from the course.

## More

Project wiki (history, techniques, pitfalls, TA rulings): https://github.com/swear01/cvsd-final-sce/wiki
