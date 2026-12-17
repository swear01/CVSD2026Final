#!/bin/bash
# O3 12/17 (MAIN B): cold-branch unloading on O2 s3 (latest finished lt15, r2r -0.007 n12 tns -0.029), host3 1 LOOP.
# eco8_o3cb.tcl = eco8_o3sw.tcl + o3_cold_phase (O3COLD=1); keep = gap sum drop >= O2KEEPG + relaxed guards; stop-loss 15 steps / 20 ps.
here=/home/user/.agent-worktrees/cvsd-final-sce-main/exp/o3/rows
bash $here/memgate.sh 70
cd /home/user/.agent-worktrees/cvsd-final-sce-main/exp/o2/rows/eco
ECO=eco8_o3cb.tcl O2ANYHOST=1 O3COLD=1 O3COLDS=0.050 O3CSTOP=15 O2NOR2R=1 O2RELAX=1 O2TGT=0.003 O2DRIFT=0.003 O2FLOOR=0.010 O2KEEPG=0.001 O2CAP=40 O2ROOMX=20 O2ROOMN=3 O2NATN=30 bash launch_eco_r8.sh cb1 /var/tmp/o2r97_s3.jLPD4mQP; echo "$(date +%T) cb1 rc=$?"
