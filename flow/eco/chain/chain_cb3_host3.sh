#!/bin/bash
# O3 12/17 (MAIN, v23.1 candidate): cb3 on host3, base = cb2 packaged final (/var/tmp/o2r97_cb2.5X42er0T, gap 0.011 = its best_gap; FINAL clean).
# Replay ep1's U49710 AOI22X2->AOI22X4 through the cb keep rule, then continue the cold-branch search, 20 steps max (O2CAP 21 = 1 replay + 20; O3CSTOP off).
# launch_eco_r8.sh runs 4 sims @1.600 + PHY itself when its pre-gate passes; MAIN's gate (r2r >= -0.005, sramin >= 0, walls unchanged, FINAL clean) is checked after.
here=/home/user/.agent-worktrees/cvsd-final-sce-main/exp/o3/rows
bash $here/memgate.sh 70
cd /home/user/.agent-worktrees/cvsd-final-sce-main/exp/o2/rows/eco
ECO=eco8_o3cb2.tcl O2ANYHOST=1 O3COLD=1 O3COLDS=0.050 O3CSTOP=999 O3COLDLIST="U49710:AOI22X4" O2NOR2R=1 O2RELAX=1 O2TGT=0.003 O2DRIFT=0.003 O2FLOOR=0.010 O2KEEPG=0.001 O2CAP=21 O2ROOMX=20 O2ROOMN=3 O2NATN=30 bash launch_eco_r8.sh cb3 /var/tmp/o2r97_cb2.5X42er0T; echo "$(date +%T) cb3 rc=$?"
