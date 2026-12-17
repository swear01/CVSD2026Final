# flow/: scripts that produced v23.1

Every file here was moved from the tree at tag `archive/pre-cleanup-1218` (`git show archive/pre-cleanup-1218:<old path>`).
Scripts are historical records. They still point at the old absolute paths (`~/.agent-worktrees/cvsd-final-sce-main/exp/...`,
`~/.local/state/r1540x/...`, `/var/tmp/...`), so they do not run from this layout without editing.

v23.1 = a14c RTL (`SCE.v` sha f0022377) -> DC (`SCE_syn.v` 3d0b5590) -> reclaim netlist -> 97-row APR draw 8650 (CTS leaf transition 0.15, "lt15")
-> TA-DB export (SI on + A76) -> data/clock ECO chain e8a..e8t, s3, s4d, cb2, cb3 -> pack -> sign-off.
Trace sources: first line of `V23.1_MANIFEST.sha256`, `docs/LEDGER.md` (12/17 entries), `docs/acceptance/`, the `base`/`work` pointer files of each ECO step.

## Order

| # | Step | Files here | Original path in archive/pre-cleanup-1218 |
|---|---|---|---|
| 1 | DC synthesis of a14c (1.90 ns u30 recipe) | `syn/syn.tcl`, `syn/SCE_dc.sdc`, `syn/flist.sv`, `syn/MANIFEST.txt` | `exp/o2/svf/a14c/{syn.tcl,SCE_dc.sdc,flist.sv}`, `exp/o2/svf/MANIFEST.txt`. MANIFEST lists SCE.v f0022377 and SCE_syn.v 3d0b5590, the same as 01_RTL and 03_GATE. |
| 2 | 97-row draw seed 8650, CTSLT 0.15 (place, CTS, route, post-route loops, G2 screen) | `apr/draw_lt.sh` (entry), `apr/sion/` (kit: `seed.sh`, `run_one_g3r.sh`, `place_g3p.sh`, `route_g3p.sh`, `score*.tcl`, `a76.tcl`, `flow.diff`) | `exp/o3/rows/draw_lt.sh`, `exp/o3/a14cdraw/sion/*` |
| 3 | TA DB export (QN ECO, SI on, A76, STA/SDF at 2.90) and 1.600 guide STA | `apr/ta_r.sh`, `apr/shipv20/` | `exp/o2/rows/ta_r.sh`, `exp/o3/shipv20/*` (runs/, logs not kept) |
| 4 | 1.600 / 1.580 census | `apr/census.sh`, `apr/census.tcl`, `apr/sta.tcl`, `apr/a76.tcl` | `exp/o2/rows/{census.sh,census.tcl,sta.tcl,a76.tcl}` |
| 5 | ECO chain, base `a1ship_o2a14c8650r97` -> e8a -> e8b -> e8f -> e8g -> e8h -> e8i -> e8j -> e8o -> e8t -> s3 -> s4d -> cb2 -> cb3 | `eco/eco8.tcl`, `eco/eco8_o3cb.tcl`, `eco/eco8_o3cb2.tcl`, `eco/launch_eco_r8.sh`, `eco/kit/`, `eco/chain/chain_cb{1,2,3}_host3.sh`, `eco/memgate.sh` (in `chain/`), `eco/steps/<step>/{eco.tcl,env,base,allow_master}` | `exp/o2/rows/eco/*` (scripts, steps), `exp/o3/rows/chain_cb*_host3.sh`, `exp/o3/rows/memgate.sh`, `exp/o3/e8690/*` |
| 6 | Sign-off: ICV DRC/LVS, preflight, QN/empty-module, Q25; 1 ps sims at 1.600; restore from tar; TA-TB sims; Formality | `signoff/phy/`, `signoff/phy_rerun.sh`, `signoff/gdsref.py`, `signoff/sim/`, `signoff/kit/`, `signoff/lec/` | `exp/o3/shipv20/{phy,sim}/*`, `exp/o1/r97_seal/{phy_rerun.sh,gdsref.py}`, `exp/o1/FINAL_v231/ev/{kit,lec}/*` |
| 7 | Pack tar `team055_final_v23.1_1600.tar.gz` (run as `V23TAG=v23.1 V23SRC=cb3 pack23.py <W>`), then ADFP/COOL submission tars | `pack/pack23.py`, `pack/pack231.sh` | `exp/o1/r97_seal/v23/pack23.py`, `exp/o3/report231/pack231.sh` |

ECO notes: `cb1` branched from `s3` and was not on the final path (kept as the record where the cold-branch search started; cb2 replays its kept downsizes).
`cb3` = cb2 + the U49710 AOI22X2->X4 replay; `ep1` (v23) = s4d + U49710 and is not part of v23.1. `eco.tcl` in a step directory is the script as it ran in that step (they differ from `eco8*.tcl`).
Step outputs (reports, sims, DBs) are not kept; DB paths in `base`/`work` are old `/var/tmp` locations on host2/host3.

## Not in the repo (could not be traced to a tracked file)

- Reclaim / FIT step that turned the DC netlist into `reclaim.v` (fed091bc) and `qcap.tcl` (75426169): lived under `~/.local/state/r1540x/w1-exec/` (`dbt100`, `ocfq/a1a14cv`), never tracked. `exp/o2/area96/rc_var.sh` is a later variant, not the run that made v23.1.
- Innovus base scripts called by `apr/sion/seed.sh`: `stable_hash.py`, `rankfix/watch.py` (`exp/a1/...`), `w3_tool.sh`, `invenv.sh`; `exp/a1/` and most of `exp/a3/` were never tracked.
- `pack23.py` imports `verify_seal.normalized_sdc` from `exp/a2/ta80/` (untracked) and the v22.1 reference tar (3f0af8cd), and `~/.local/state/eco155/kit/nooverlap.py`.
- `phy_rerun.sh` calls `exp/a1/si/ship/phy/` (untracked); `signoff/phy/` is the closest tracked copy (`exp/o3/shipv20/phy`), not proven identical.
- The exact command lines used for steps 3-4 of this particular seed are not recorded as one script; `ta_r.sh` and `draw_lt.sh` show the intended call (`draw_lt.sh 8650 50 47`, `ta_r.sh 8650 97`, `TSUF=lt15`) from the ledger and queue, not from a run log.
- Intermediate ECO steps e8c-e8e and the e8a-e8b sub-variants not on the base chain were dropped. The `a1ship_o2a14c8650r97` DB itself (first ECO base) has no tracked producer script beyond step 3.
