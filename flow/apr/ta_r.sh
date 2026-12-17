#!/bin/bash
# O2: TA DB (O3 shipv20 export "on": QN ECO + SI on + A76 + STA/SDF 2.90) of a fewer-rows a14c draw, on the draw host, then 1.600 guide STA.
# usage: ta_r.sh SEED ROWS   (runs on the host in ds/<draw>.host)
set -eo pipefail
s=$1; r=$2
K=/home/user/.agent-worktrees/cvsd-final-sce-main/exp/o3/shipv20
e=$HOME/.local/state/r1540x/w1-exec/dbt100
dd=$e/ds/oc_a3a14cv_qf_${s}c168si76r${r}_${DSUF:-aims35}
grep -qx ROUTED "$dd/done"
test "$(sed -n 1p "$dd/raw_handoff/host_db_inputs.txt")" = "$(hostname -s)"
src=$(cat "$dd/location")
o=$K/runs/ona14c${s}r$r${TSUF:-}; mkdir "$o"
w=$(mktemp -d /var/tmp/a1ship_o2a14c${s}r$r.XXXXXXXX); echo "$w" > "$o/work"; mkdir "$w/DBS"
echo "$(hostname -s) $src (O2 rows ${r}r $s)" > "$o/source"
(cd "$src" && tar -chf - DBS/pr_trim.dat netlist.v instdump.txt qcap.tcl) | tar -xf - -C "$w"
cmp "$w/netlist.v" $e/oc_a3a14cv_qf/reclaim.v; cmp "$w/qcap.tcl" $e/oc_a3a14cv_qf/qcap.tcl
bash "$K/export.sh" on a14c${s}r$r${TSUF:-}
test -s "$o/sta.json"; grep 'E FINAL VERIFY' "$o/settings.txt"
# 1.600 guide STA (SI on + A76, unc 0) = O3 sta0 recipe
g=/var/tmp/o2.rows_sta_${s}r$r${TSUF:-}; rm -rf $g; mkdir -p $g/DBS $g/out $g/tmp; cd $g
cp -a "$w/pkg/final.dat" DBS/src.dat
cp /home/user/.agent-worktrees/cvsd-final-sce-main/exp/o2/rows/sta.tcl /home/user/.agent-worktrees/cvsd-final-sce-main/exp/o2/rows/a76.tcl .
ln -sfn $HOME/cvsd_final_apr/b2/library library; ln -sfn $HOME/cvsd_final_apr/b2/sram_1024x8_t13 sram_1024x8_t13
source $HOME/cvsd_final_apr/invenv.sh >/dev/null 2>&1; export TMPDIR=$g/tmp
timeout -k 300 1500 innovus -no_gui -overwrite -files sta.tcl -log sta > sta.out 2>&1 </dev/null || true
grep -E "^E O3" sta.out | sed "s/O3_E8690_1600/O2_ROWS_${s}r$r${TSUF:-}/" | tee /home/user/.agent-worktrees/cvsd-final-sce-main/exp/o2/rows/runs/${s}r$r${TSUF:-}.guide
cp out/paths.rpt out/ends.tsv /home/user/.agent-worktrees/cvsd-final-sce-main/exp/o2/rows/runs/ 2>/dev/null && mv /home/user/.agent-worktrees/cvsd-final-sce-main/exp/o2/rows/runs/paths.rpt /home/user/.agent-worktrees/cvsd-final-sce-main/exp/o2/rows/runs/${s}r$r${TSUF:-}.paths.rpt && mv /home/user/.agent-worktrees/cvsd-final-sce-main/exp/o2/rows/runs/ends.tsv /home/user/.agent-worktrees/cvsd-final-sce-main/exp/o2/rows/runs/${s}r$r${TSUF:-}.ends.tsv
