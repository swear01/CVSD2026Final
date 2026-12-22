# CVSD final project: Seam Carving Engine (SCE), team055

Hardware seam-carving engine for an 188x128 8-bit image (remove `i_seam_num` = 8..32 vertical seams with forward energy, stream the result out).
Flow: RTL -> Design Compiler synthesis -> Innovus place-and-route -> gate-level and post-layout simulation. TSMC 0.13 um; 28 `sram_1024x8_t13` macros (24 image + 4 back-pointer).
Spec: `docs/materials/115-1_final.pdf`. Design notes: `docs/NOTES.md`.

## Final result: v26.1 (submission v6, 2026-12-22)

| Item | Value |
|---|---|
| Clock period (declared) | 1.600 ns |
| Cycles PAT2 + PAT5 | 90,026 (42,894 + 47,132) |
| Die area | 2,677,466.878 um^2 (97 standard-cell rows) |
| Score proxy AT = area x period x cycles | 3.85667e11 (same as v23.1 and v23.2) |
| Checks passed | STA at APR CYCLE 2.90 (setup +0.298, hold +0.004 ns), RTL/gate/post simulation PAT0-5, 13 adversarial cases, Innovus and ICV DRC, LEC of the DC netlist against the layout, full confirmation run on ADFP |
| Not fully passed | Formality RTL against the DC netlist: 9,159 pass, 2,268 fail, cause not fully proven. Raw ICV LVS is FAIL on the SRAM black-box ports only |
| Submitted | ADFP `cvsd_hw_team055_final_v6.tar.gz`, sha256 `1ca312dc233a67017aaaa1c71f73c423ff0a562dcd45e05c3f72ba5e59e7f67c`; COOL attempt 4 `team055_final_v6.tar.gz`, sha256 `d5860a182c434834a3496422e5a71d1aec8865985a651bed8fc11380f3c549a9` |

v26.1 replaces v23.2 because v23.2 broke two reset rulings: `i_rst` was registered before use (A113) and `o_out_valid` went low too late (A162).
Acceptance details: `docs/acceptance/v6/RESULT.md`. Older versions: `docs/acceptance/` (v23.1, v4, v5).

## Directory guide

| Path | Contents |
|---|---|
| `00_TB` .. `05_POST`, `reports/`, `sram_*` | Submission files (testbench, RTL, synthesis, gate netlist, APR database and reports, post-layout netlist, design.spec, SRAM kits). Byte-exact v26.1 package files plus the `*_run` and `99_clean` helpers; do not edit. |
| `V26.1_MANIFEST.sha256` | Checksums of the submission files. Line format `sha size label path`. Large binaries (SDF, GDS, `final.dat`) are not tracked in git; they are in the v26.1 GitHub Release tar, so run the check inside the extracted tar. |
| `docs/` | `LEDGER.md` full decision and result log; `NOTES.md` design notes; `LEMMAS.md` proven bounds; `goal/` compliance, bounds and seal notes; `report/` report draft, materials, layout shots; `acceptance/` acceptance evidence per version; `materials/` course spec and starter kit. |
| `flow/` | Scripts, not runnable as-is. `v4/`, `v5/`, `v6/` hold the later flows (v26.1 = `v6/`, ADFP check in `v6/adfp/`); the other directories are v23.1, see `flow/README.md`. |
| `tools/` | General helpers (golden model `tools/model/sce.py`, cycle model, lemma checks, sim and syn wrappers). |

Experiment runs, logs and older candidates were removed from this tree. Full history: tag `archive/pre-cleanup-1218`
(`git show archive/pre-cleanup-1218:<old path>`).

## Verify v26.1

```bash
# copy the manifest into the extracted release tar (team055_final/) and run there: every submission file must match the manifest (format: sha size label path)
awk 'NR>1 && $1 !~ /^#/ {print $1"  "$4}' V26.1_MANIFEST.sha256 | sha256sum -c --quiet && echo ALL OK
```

Simulations need VCS and the TSMC libraries. Run `01_run`, `03_run`, `05_run` in `01_RTL`, `03_GATE`, `05_POST` (filelists `rtl_sim.f`, `gate_sim.f`, `post_sim.f`).
Expected cycles: PAT0 18464, PAT2 42894, PAT5 47132. The 1 ps post-layout results are in `docs/acceptance/v6/sims.txt`.

## Rebuild from the trace

v26.1: DC `h54yu30c40` -> APR draw 8740 -> ECO steps s1, s2, t2, t4, t5, t6 (`flow/v6/eco/steps`) -> `pack6.sh` -> `sign6.sh`. v23.1: `flow/README.md` lists the steps (DC a14c -> 97-row APR draw 8650 -> ECO chain -> pack -> sign-off) with original paths, and what was never tracked.

## More

Project wiki (history, architecture, techniques by type, pitfalls, TA rulings, figures): https://github.com/swear01/cvsd-final-sce/wiki
