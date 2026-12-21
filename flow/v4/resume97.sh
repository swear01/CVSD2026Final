#!/bin/bash
# resume97.sh NAME SEED SFX ROWS TAG : finish a v4 draw whose post-route loop ran out of memory, from DBS/pr_best (flow's own LOOPBEST tail), then trim, G2, TA
set -eo pipefail
name=$1; s=$2; sfx=$3; r=$4; tag=$5; e=$HOME/.local/state/r1540x/w1-exec/dbt100; K=$HOME/.agent-worktrees/cvsd-final-sce-main/exp/o3
pl=ds/oc_${name}_${s}${sfx}; d=$e/${pl}_aims35; S=$(cat $d/location); cd $S
test -d DBS/pr_best.dat; test ! -e DBS/pr.dat; cmp netlist.v $e/oc_$name/reclaim.v; cmp qcap.tcl $e/oc_$name/qcap.tcl
{ sed -n '1,10p' flow.tcl | sed 's|restoreDesign DBS/place.dat SCE|restoreDesign DBS/pr_best.dat SCE|'
  echo 'setMultiCpuUsage -localCpu $::env(CPUS)'; echo 'set SPLIT [envd SPLIT 0]'; sed -n '1,/^set ::aimW /p' aim_grp.tcl
  echo 'set cells [dbGet [dbGet -p2 top.insts.cell.name sram_1024x8_t13].name]'; echo 'if {[llength $cells] != 28} {error "invalid SRAM count"}'
  echo 'source $::env(SIHOME)/a76.tcl'; echo 'puts "O3_RESTORED pr_best"'
  sed -n '/^  freeDesign; restoreDesign DBS\/pr_best.dat SCE$/,$p' flow.tcl | sed '1d; s/^}$//'; } > resume.tcl
grep -c restoreDesign resume.tcl | grep -qx 1; ! grep -q 'routeDesign\|optDesign\|ecoRoute' resume.tcl; grep -q 'a1_enable pr_best' resume.tcl
while IFS= read -r -d '' v; do case $v in PATH=*|HOME=*|BASH*|_=*|PWD=*|SHLVL=*) ;; *) export "$v";; esac; done < /var/tmp/v4/env97.bin
source "$HOME/cvsd_final_apr/invenv.sh" >/dev/null 2>&1 || true
export SIHOME=$K/a14cdraw/sion ARM=a76 PULSE_STOP=0 TMPDIR=$S/tmp TMP=$S/tmp TEMP=$S/tmp CDS_TMPDIR=$S/tmp; k=$HOME/.local/state/r1540x/w1-exec
SCE378_TCL=resume.tcl bash "$k/ocfq/unionkit/w3_tool.sh" timeout 3600 innovus -no_gui -overwrite -files run.tcl -log cts_resume > cts_resume.out 2>&1 </dev/null || { tail -30 cts_resume.out; exit 1; }
grep '^SCE376 V3_SPLIT_ROUTED\|^SCE334 LOOPEND' cts_resume.out; grep -q '^A1_A76 pr_save' cts_resume.out
dest=$d; test -s DBS/pr && test -d DBS/pr.dat
sed -n '/^trimlog=j5_trim.out/,/^python3 "\$HOME.*latency_audit.py/p' "$SIHOME/route_g3p.sh" > trim.sh; source trim.sh
date -Is >> $d/times; echo ROUTED > $d/done
cd $e; db=$S/DBS/pr_trim; mkdir -p "$d/raw_handoff"; python3 -I stable_hash.py "$db" "$d/raw_handoff"
{ hostname -s; echo "$db"; echo "$e/oc_$name/reclaim.v"; echo "$d"; } > "$d/raw_handoff/host_db_inputs.txt"
bash "$SIHOME/score_stock_p156.sh" "$db" "$d/raw" 0
if grep -q '^SELFLOOP ' "$d/raw/xnx"; then echo SELFLOOP; exit 3; fi
g=$(grep '^E W2_G2 @' "$d/raw/g2.txt" | head -1); echo "$g" | tee $K/c96kit/runs/$tag.g2; echo "$g" > $K/c96kit/runs/$tag.screen
bash $K/c96kit/ta.sh $name $s $r $sfx $tag
