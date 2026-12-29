# CVSD final project: Seam Carving Engine (SCE), team055

Hardware seam-carving engine for an 188x128 8-bit image (remove `i_seam_num` = 8..32 vertical seams with forward energy, stream the result out).
Flow: RTL -> Design Compiler synthesis -> Innovus place-and-route -> gate-level and post-layout simulation. TSMC 0.13 um; 32 `sram_1024x8_t13` macros (24 image, 5 pointer, 3 border).
Architecture: `docs/report/v16` (report of this version). `flow/v7/SPEC.md` was written for v27.1 and explains the basic idea and the data formats of that version.

## Team

team055: [swear01](https://github.com/swear01) and [No-one-Here1111](https://github.com/No-one-Here1111).

## Final result: v27.10 (submission v16, 2026-12-23 22:45)

| Item | Value |
|---|---|
| Clock period (declared) | 1.54 ns |
| Cycles PAT2 + PAT5 | 57,691 (28,124 + 29,567) |
| Die area | 3,502,272.578 um^2 (150 standard-cell rows) |
| Score proxy AT = area x period x cycles | 3.11156e11 (v27.9: 3.15197e11; v27.8: 3.18436e11; v27.7: 3.20011e11; v27.6: 3.20356e11; v27.5: 3.22148e11; v27.4: 3.26278e11; v27.3: 3.33571e11; v27.2: 3.45317e11; v27.1: 3.62773e11; v26.1: 3.85667e11, -19.32 %). The hidden image PAT7 is not included |
| Checks passed | STA at APR CYCLE 2.900 (setup +0.288, hold +0.000 ns), RTL/gate/post simulation PAT0-5, post-layout also at 1 ps, Innovus and ICV DRC, Formality of the DC netlist against the layout (19,742 pass, 0 fail), full package check on ADFP |
| Not fully passed or open | Raw ICV LVS is FAIL on the SRAM black-box ports only. The margins are thin: worst setup 0.000 ns at 1.54 ns. Our own estimate of the static supply drop is larger than what the timing corner covers. Six clock inverters were swapped by hand after routing, and the clock pairs before the SRAMs also lengthen the clock-low time; both follow our own reading of the TA answers. A post-layout simulation with `+mindelays` at 1.54 ns fails; the official filelist uses `+maxdelays`, which passes. One original tool log was deleted by mistake, although the TAs ask to keep all logs until grading is completed (#1001154). The new version is not faster on every image. More in `docs/acceptance/v16/RESULT.md` |
| Submitted | ADFP `cvsd_hw_team055_final_v16.tar.gz`, sha256 `f9b637e71fb484bf5fa9ea0fa51f5af0c5a39ceb35b0f3279d911e41d2ff9f20`; COOL attempt 14 `team055_final_v16.tar.gz`, sha256 `de8b44f250e40501d8fdf31961d81b95f01d81b429796a33a69fa84179adb18e` |

v27.10 replaces v27.9 (submission v15, 1.56 ns, 3,502,272.578 um^2, 57,691 cycles). Only the layout was edited further, so that the period drops from 1.56 to 1.54 ns; AT is 1.28 % lower. RTL, synthesis, die and cycles are the same.

Architecture since v27.1: the path costs are computed from the top and from the bottom at the same time, and each pass recomputes only the columns that the last seam can have changed. New in v27.9 and unchanged here (architecture U): in the upper half the recomputed window can start and end at every slab border instead of only at every second one; a predictor makes a window wider in advance when its border check is expected to fail; and for one window shape the join of the two halves waits one cycle more, so that it never reads a value too early.
Older versions: `docs/acceptance/` and the GitHub Releases.

## Directory guide

| Path | Contents |
|---|---|
| `01_RTL` .. `05_POST`, `reports/` | Our RTL, `design.spec` and the run helpers of the v27.10 package. |
| `V27.10_MANIFEST.sha256` | Checksums of all submission files. Line format `sha size label path`. Lines marked `v27.10*` are files that were generated again on the ADFP machine: same content, other date lines. Many of the listed files are no longer here, see below. |
| `docs/` | `acceptance/` evidence per version; `report/` report sources; `LEDGER.md`, `NOTES.md`, `LEMMAS.md`, `goal/` cover the designs up to v26.1. |
| `flow/` | Scripts, not runnable as-is. v27.10 = `v7/` (split RTL sources, synthesis, sign-off, packaging, test bench, C++ model) with the current RTL, synthesis run and test bench changes in `v15/` and the current layout run in `v16/`; shared working scripts in `v7_tools/`; `v4/` to `v6/` and the other directories are older, see `flow/README.md`. |
| `tools/` | General helpers for the older designs (golden model `tools/model/sce.py`, cycle model, lemma checks, sim and syn wrappers). |

Experiment runs, logs and older candidates were removed from this tree. Full history: tag `archive/pre-cleanup-1218`
(`git show archive/pre-cleanup-1218:<old path>`).

## Verify v27.10

```bash
# in the repository root: checks every tracked submission file
awk '$1 !~ /^#/ {print $1"  "$4}' V27.10_MANIFEST.sha256 | sha256sum -c --quiet --ignore-missing && echo ALL OK
```

Simulations need VCS, the TSMC libraries and the netlists and SDF from the archive. Run `01_run`, `03_run`, `05_run` in `01_RTL`, `03_GATE`, `05_POST`.
Expected cycles PAT0-5: 15,613, 18,706, 28,124, 18,088, 25,699, 29,567. Periods: RTL 10.0, gate 3.5, post 1.54 ns.
`00_TB/testbench.sv` is the course testbench version 3 (sha256 `28435f2a…`). All sign-off simulations of the submitted versions since v27.1 use it, with only `PERIOD` set to the tested period and, for the 1 ps runs, the timescale changed. Versions of this repository up to v27.3 had the first course file here, which changes `i_rst` exactly on the clock edge. The LEF in `sram_1024x8_t13/` is still the first course version; the layouts use version 3.

## Presentation

The presentation on 2026-12-29 is a web page that renders live: open `docs/talk/index.html` in Chrome. An AI voice gives the whole talk ([how to use and change it](docs/talk/README.md)).

The [slides](docs/slides/slides.pdf) in `docs/slides/` are the last backup; [notes.pdf](docs/slides/notes.pdf) also has the script. Run `make` there to rebuild both, and commit the PDFs with the source.

## More

Project wiki (history, techniques, pitfalls, TA rulings): https://github.com/swear01/cvsd-final-sce/wiki

## What is not in this repository

On 2026-12-30 the whole git history was rewritten. Removed from every commit: SRAM and standard-cell files, technology data, netlists, SDF, GDS, EDA tool logs and reports, and the course's spec, testbench and patterns. E-mail addresses, IP addresses, student IDs and machine names were replaced. All commits, dates and messages were kept, but every hash changed: `docs/history-map.tsv` lists old and new hashes. Release archives with such files were removed too. Older documents may still point to files that are gone.
