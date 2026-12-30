# flow/: scripts that produced v23.1 (v27.10 is in `v16/`, v26.1 in `v6/`)

Every file here was moved from the tree at tag `archive/pre-cleanup-1218` (`git show archive/pre-cleanup-1218:<old path>`).
Scripts are historical records. They still point at the old absolute paths (saved copies of untracked inputs: see `inputs_v231/` below) (`~/.agent-worktrees/cvsd-final-sce-main/exp/...`,
`~/.local/state/r1540x/...`, `/var/tmp/...`), so they do not run from this layout without editing.

v23.1 = a14c RTL (`SCE.v` sha f0022377) -> DC (`SCE_syn.v` 3d0b5590) -> reclaim netlist -> 97-row APR draw 8650 (CTS leaf transition 0.15, "lt15")
-> TA-DB export (SI on + A76) -> data/clock ECO chain e8a..e8t, s3, s4d, cb2, cb3 -> pack -> sign-off.
Trace sources: first line of `docs/acceptance/V23.1_MANIFEST.sha256`, our working log (12/17 entries, not in this repository), `docs/acceptance/`, the `base`/`work` pointer files of each ECO step.

## Order

| # | Step | Files here | Original path in archive/pre-cleanup-1218 |
|---|---|---|---|
| 1 | DC synthesis of a14c (1.90 ns u30 recipe) | `syn/syn.tcl` (only our own lines), `syn/MANIFEST.txt`; `SCE_dc.sdc` and `flist.sv` are not here | `exp/o2/svf/a14c/{syn.tcl,SCE_dc.sdc,flist.sv}`, `exp/o2/svf/MANIFEST.txt`. MANIFEST lists SCE.v f0022377 and SCE_syn.v 3d0b5590, the same as 01_RTL and 03_GATE. |
| 2 | 97-row draw seed 8650, CTSLT 0.15 (place, CTS, route, post-route loops, G2 screen) | `apr/draw_lt.sh` (entry), `apr/sion/` (kit: `seed.sh`, `run_one_g3r.sh`, `place_g3p.sh`, `route_g3p.sh`, `score*.tcl`, `a76.tcl`, `flow.diff`) | `exp/o3/rows/draw_lt.sh`, `exp/o3/a14cdraw/sion/*` |
| 3 | TA DB export (QN ECO, SI on, A76, STA/SDF at 2.90) and 1.600 guide STA | `apr/ta_r.sh`, `apr/shipv20/` | `exp/o2/rows/ta_r.sh`, `exp/o3/shipv20/*` (runs/, logs not kept) |
| 4 | 1.600 / 1.580 census | `apr/census.sh`, `apr/census.tcl`, `apr/sta.tcl`, `apr/a76.tcl` | `exp/o2/rows/{census.sh,census.tcl,sta.tcl,a76.tcl}` |
| 5 | ECO chain, base `a1ship_o2a14c8650r97` -> e8a -> e8b -> e8f -> e8g -> e8h -> e8i -> e8j -> e8o -> e8t -> s3 -> s4d -> cb2 -> cb3 | `eco/eco8.tcl`, `eco/eco8_o3cb.tcl`, `eco/eco8_o3cb2.tcl`, `eco/launch_eco_r8.sh`, `eco/kit/`, `eco/chain/chain_cb{1,2,3}_host3.sh`, `eco/chain/memgate.sh`, `eco/steps/<step>/{eco.tcl,env,base,allow_master}` | `exp/o2/rows/eco/*` (scripts, steps), `exp/o3/rows/chain_cb*_host3.sh`, `exp/o3/rows/memgate.sh`, `exp/o3/e8690/*` |
| 6 | Sign-off: ICV DRC/LVS, preflight, QN/empty-module, Q25; 1 ps sims at 1.600; restore from tar; TA-TB sims; Formality | `signoff/phy/`, `signoff/phy_rerun.sh`, `signoff/gdsref.py`, `signoff/sim/`, `signoff/kit/`, `signoff/lec/` | `exp/o3/shipv20/{phy,sim}/*`, `exp/o1/r97_seal/{phy_rerun.sh,gdsref.py}`, `exp/o1/FINAL_v231/ev/{kit,lec}/*` |
| 7 | Pack tar `team055_final_v23.1_1600.tar.gz` (run as `V23TAG=v23.1 V23SRC=cb3 pack23.py <W>`), then ADFP/COOL submission tars | `pack/pack23.py`, `pack/pack231.sh` | `exp/o1/r97_seal/v23/pack23.py`, `exp/o3/report231/pack231.sh` |

ECO notes: `cb1` branched from `s3` and was not on the final path (kept as the record where the cold-branch search started; cb2 replays its kept downsizes).
`cb3` = cb2 + the U49710 AOI22X2->X4 replay; `ep1` (v23) = s4d + U49710 and is not part of v23.1. `eco.tcl` in a step directory is the script as it ran in that step (they differ from `eco8*.tcl`).
Step outputs (reports, sims, DBs) are not kept; DB paths in `base`/`work` are old `/var/tmp` locations on host2/host3.

## Inputs saved in `inputs_v231/` (12/18, before deleting untracked exp/a1-a3)

Files that a v23.1 rerun needs and that lived only outside git are copied under `inputs_v231/` with their original relative paths; `inputs_v231/SHA256SUMS` lists them. Scripts still point at the old paths; point them here when rerunning.

- `ext/r1540x/w1-exec/dbt100/oc_a3a14cv_qf/{reclaim.v,qcap.tcl}` (fed091bc, 75426169): reclaim/FIT outputs that fed APR (from `~/.local/state/r1540x/...`). The reclaim run's own script was never tracked; `exp/o2/area96/rc_var.sh` in the archive tag is a later variant.
- Innovus base scripts called by `apr/sion/seed.sh`: `ext/r1540x/w1-exec/dbt100/stable_hash.py`, `ext/r1540x/w1-exec/ocfq/unionkit/w3_tool.sh`, `ext/cvsd_final_apr/invenv.sh`. `rankfix/watch.py` (old `exp/a1/rankfix/`) is tracked as `apr/sion/watch.py` (same sha f541d635); set `WATCH_PY` to it.
- `pack23.py` imports `normalized_sdc` from `exp/a2/ta80/verify_seal.py`, now `inputs_v231/exp/a2/ta80/verify_seal.py`. It also needs `ext/eco155/kit/nooverlap.py` and the v22.1 reference tar (3f0af8cd, 34 MB, kept at host2 `/var/tmp/v231_inputs/team055_final_8710_1600.tar.gz`, not in git).
- `phy_rerun.sh` called `exp/a1/si/ship/phy/`; set `phy=$here/phy`. `signoff/phy/` equals it except `timeout -k 300` in `run.sh`; the originals are in `inputs_v231/exp/a1/si/ship/phy/`.
- `inputs_v231/exp/o2/w160/sion/lib.tcl` is the `lib.tcl` that `apr/sta.tcl` and `eco/kit/*.tcl` source (never tracked; differs from `apr/sion/lib.tcl`).

## Not recorded

- The exact command lines used for steps 3-4 of this particular seed are not recorded as one script; `ta_r.sh` and `draw_lt.sh` show the intended call (`draw_lt.sh 8650 50 47`, `ta_r.sh 8650 97`, `TSUF=lt15`) from the ledger and queue, not from a run log.
- Intermediate ECO steps e8c-e8e and the e8a-e8b sub-variants not on the base chain were dropped. The `a1ship_o2a14c8650r97` DB itself (first ECO base) has no tracked producer script beyond step 3.
