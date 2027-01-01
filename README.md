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
| Checks passed | STA at APR CYCLE 2.900 (setup +0.288, hold +0.000 ns), RTL/gate/post simulation PAT0-5, post-layout also at 1 ps, Innovus and ICV DRC, Formality of the DC netlist against the layout (19,742 pass, 0 fail), full package check on ADFP. Details and known limits: `docs/acceptance/v16/RESULT.md` |
| Submitted | ADFP `cvsd_hw_team055_final_v16.tar.gz`, sha256 `f9b637e71fb484bf5fa9ea0fa51f5af0c5a39ceb35b0f3279d911e41d2ff9f20`; COOL attempt 14 `team055_final_v16.tar.gz`, sha256 `de8b44f250e40501d8fdf31961d81b95f01d81b429796a33a69fa84179adb18e` |

v27.10 replaces v27.9 (submission v15, 1.56 ns, 3,502,272.578 um^2, 57,691 cycles). Only the layout was edited further, so that the period drops from 1.56 to 1.54 ns; AT is 1.28 % lower. RTL, synthesis, die and cycles are the same.

Architecture since v27.1: the path costs are computed from the top and from the bottom at the same time, and each pass recomputes only the columns that the last seam can have changed. New in v27.9 and unchanged here (architecture U): in the upper half the recomputed window can start and end at every slab border instead of only at every second one; a predictor makes a window wider in advance when its border check is expected to fail; and for one window shape the join of the two halves waits one cycle more, so that it never reads a value too early.
Older versions: `docs/acceptance/` and the version tags (`git tag`).

## Last design: v28.11 (not submitted)

After the deadline we kept going to see how far the design can go. [`final_v28.11/`](final_v28.11/README.md) has the RTL of the last version and what was checked. Its AT is 2.5863e11, 16.88 % below the submitted version: 69,765 cycles, 1.04 ns, 3,564,560.369 um^2. The period of 1.04 ns passes the post-layout simulation, but setup timing at 1.04 ns with crosstalk is not closed.

## Directory guide

| Path | Contents |
|---|---|
| `01_RTL`, `03_GATE`, `05_POST`, `reports/` | Our RTL, our lines of the simulation file lists and the values we filled in `design.spec`, from the v27.10 package. |
| `V27.10_MANIFEST.sha256` | Checksums of all submission files. Line format `sha size label path`. Lines marked `v27.10*` are files that were generated again on the ADFP machine: same content, other date lines. Of the listed files only `01_RTL/SCE.v` is here unchanged, see below. |
| `final_v28.11/` | RTL of the last design, made after the deadline and not submitted. |
| `docs/` | `acceptance/` evidence per version; `report/` report sources (they do not build as they are: the pictures of the DRC and LVS summaries are not here); `NOTES.md`, `LEMMAS.md`, `goal/` cover the designs up to v26.1. |
| `flow/` | Scripts, not runnable as-is. v27.10 = `v7/` (split RTL sources, synthesis, sign-off, packaging, test bench, C++ model) with the current RTL, synthesis run and test bench changes in `v15/` and the current layout run in `v16/`; shared working scripts in `v7_tools/`; `v4/` to `v6/` and the other directories are older, see `flow/README.md`. |
| `tools/` | General helpers for the older designs (golden model `tools/model/sce.py`, cycle model, lemma checks, sim and syn wrappers). |

Experiment runs and older candidates were removed from this tree. Of them the history keeps only our Verilog, see the end of this page: tag `archive/pre-cleanup-1218`
(`git show archive/pre-cleanup-1218:<old path>`).

## Verify v27.10

```bash
# in the repository root: checks the submitted RTL against the manifest
awk '$4 == "01_RTL/SCE.v" {print $1"  "$4}' V27.10_MANIFEST.sha256 | sha256sum -c
```

Simulations need VCS, the course package (testbench, patterns, run scripts, SRAM and cell library) and, after synthesis, a netlist and SDF of your own; none of these are here.
Expected cycles PAT0-5: 15,613, 18,706, 28,124, 18,088, 25,699, 29,567. Periods: RTL 10.0, gate 3.5, post 1.54 ns.
All sign-off simulations of the submitted versions since v27.1 use the course testbench version 3 (sha256 `28435f2a…`), with only `PERIOD` set to the tested period and, for the 1 ps runs, the timescale changed.

## Presentation

The presentation on 2026-12-29 is a web page that renders live: open `docs/talk/index.html` in Chrome. An AI voice gives the whole talk ([how to use and change it](docs/talk/README.md)).

The [slides](docs/slides/slides.pdf) in `docs/slides/` are the last backup; [notes.pdf](docs/slides/notes.pdf) also has the script. Run `make` there to rebuild both, and commit the PDFs with the source.

## What is not in this repository

Some material belongs to the course or to the tool and library vendors, and we may not pass it on. It was therefore removed from the whole git history at the end of December 2026: library and SRAM files, numbers of the library cells, rules of the process, netlists, layout files, tool reports, the course's specification, testbench, patterns and scripts, and quoted posts of the course forum. Two small images of the course patterns are still in the talk and the slides, which use them as examples; `docs/talk/README.md` names the sources of all photos. Our working log, account data, and names of machines and install paths were removed or replaced as well.

Marks such as `[lib value]`, 「（元件庫延遲表已移除）」 and 「（含元件庫延遲的段落已移除）」 (a table or paragraph with cell delays), `[course template lines removed]`, `host3`, `/path/to/cell_library` and the note 「原文略，見課程討論區」 (forum text left out, with the number of the post) show where something was taken out. Scripts with such marks do not run as they are, and older documents may point to files that are gone.

The directory of the early experiments, `exp/`, is not in `main`. In the history it has only our RTL and Verilog verification files; the programs, notes, run scripts, logs and results in it were removed as whole files, and so were the layout scripts in `04_APR/` and `kit/`. The commits that changed only such files are still there with their messages and dates, but without a file change.

The commits kept their dates, order and parents, but every hash changed, and some messages had names of machines replaced. Eight commits of the old repository were not carried over: seven from a side branch and one former version of the web page. `docs/history-map.tsv` lists the old and the new hash of the commits of the old repository; those eight have `-` as the new hash. The few commits made after the first rewrite are not in the list, because they never had an old hash. Hashes inside older documents and scripts are still the old ones.
