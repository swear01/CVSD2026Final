#!/bin/bash
# O3 12/17 (MAIN B / O2 s4d): host3 1 LOOP: wait cb1 (chain pid 3552484, incl. its sims) -> cb2 on s4d (s3 + fcn_r_3_0 sib): replay cb1's 9 kept downsizes, then continue cold-branch search.
# eco8_o3cb2.tcl = eco8.tcl @6b5e9d64 (float-guard fix) + O2KEEPG + cold phase (+ O3COLDLIST replay, best gap DB saved to DBS/best_gap.dat).
here=/home/user/.agent-worktrees/cvsd-final-sce-main/exp/o3/rows
while kill -0 3552484 2>/dev/null; do sleep 60; done; echo "$(date +%T) cb1 gone"
bash $here/memgate.sh 70
cd /home/user/.agent-worktrees/cvsd-final-sce-main/exp/o2/rows/eco
ECO=eco8_o3cb2.tcl O2ANYHOST=1 O3COLD=1 O3COLDS=0.050 O3CSTOP=15 O3COLDLIST="U47171:NAND2X1 U53079:NAND2X1 U30198:NAND2X1 U29308:NAND2X1 U53078:NAND2X1 U30199:NAND2XL U29195:NAND2XL U52868:AOI22X2 U30621:OAI22X1" O2NOR2R=1 O2RELAX=1 O2TGT=0.003 O2DRIFT=0.003 O2FLOOR=0.010 O2KEEPG=0.001 O2CAP=50 O2ROOMX=20 O2ROOMN=3 O2NATN=30 bash launch_eco_r8.sh cb2 /var/tmp/o2r97_s4d.RrdrQ3Fi; echo "$(date +%T) cb2 rc=$?"
