# CVSD final project: Seam Carving Engine (SCE), team055

Hardware seam-carving engine for an 188x128 8-bit image (remove `i_seam_num` = 8..32 vertical seams with forward energy, stream the result out).
Flow: RTL -> Design Compiler synthesis -> Innovus place-and-route -> gate-level and post-layout simulation. TSMC 0.13 um; 28 `sram_1024x8_t13` macros (24 image + 4 back-pointer).
Spec: `docs/materials/115-1_final.pdf`. Design notes: `docs/NOTES.md`.

## Final result: v23.1

| Item | Value |
|---|---|
| Clock period (declared) | 1.600 ns |
| Cycles PAT2 + PAT5 | 90,026 (42,894 + 47,132) |
| Die area | 2,677,466.878 um^2 (97 standard-cell rows) |
| Score proxy AT = area x period x cycles | 3.85667e11 |
| Gates | STA at APR CYCLE 2.90 (SI on), 1 ps post-sim at 1.600 PAT0/2/5/7, ICV DRC/LVS clean, Formality LEC pass |
| Submission tar | `team055_final_v23.1_1600.tar.gz`, sha256 `ee4508ecb2d8fcf3a8a68f03c4433ace0448c3a1f937207810cc9c485608c39b` |

Acceptance details: `docs/acceptance/RESULT.md` (gate reruns) and `REVIEW.md` (rule review).

## Directory guide

| Path | Contents |
|---|---|
| `00_TB` .. `05_POST`, `reports/`, `sram_*` | Submission files (testbench, RTL, synthesis, gate netlist, APR database and reports, post-layout netlist, design.spec, SRAM kits). Byte-exact v23.1; do not edit. |
| `V23.1_MANIFEST.sha256` | Checksums of the submission files. Line format `sha size label path`. Large binaries (SDF, GDS, `final.dat`) are not tracked in git; they are in the v23.1 GitHub Release tar, so run the check inside the extracted tar. |
| `docs/` | `LEDGER.md` full decision and result log; `NOTES.md` design notes; `LEMMAS.md` proven bounds; `goal/` compliance, bounds and seal notes; `report/` report draft, materials, layout shots; `acceptance/` v23.1 acceptance evidence; `materials/` course spec and starter kit. |
| `flow/` | Scripts that produced v23.1, grouped syn, apr, eco, signoff, pack. Historical, not runnable as-is; see `flow/README.md`. |
| `tools/` | General helpers (golden model `tools/model/sce.py`, cycle model, lemma checks, sim and syn wrappers). |

Experiment runs, logs and older candidates were removed from this tree. Full history: tag `archive/pre-cleanup-1218`
(`git show archive/pre-cleanup-1218:<old path>`).

## Verify v23.1

```bash
# every submission file must match the manifest (format: sha size label path)
awk 'NR>1 && $1 !~ /^#/ {print $1"  "$4}' V23.1_MANIFEST.sha256 | sha256sum -c --quiet && echo ALL OK
```

Simulations need VCS and the TSMC libraries. Run `01_run`, `03_run`, `05_run` in `01_RTL`, `03_GATE`, `05_POST` (filelists `rtl_sim.f`, `gate_sim.f`, `post_sim.f`).
Expected cycles: PAT0 18464, PAT2 42894, PAT5 47132. The 1 ps post-layout sweep and tar restore procedure are in `docs/acceptance/RESULT.md`.

## Rebuild from the trace

`flow/README.md` lists the steps (DC a14c -> 97-row APR draw 8650 -> ECO chain -> pack -> sign-off) with original paths, and what was never tracked.

## More

Project wiki (history, architecture, techniques by type, pitfalls, TA rulings, figures): https://github.com/swear01/cvsd-final-sce/wiki
