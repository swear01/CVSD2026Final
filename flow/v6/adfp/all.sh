#!/bin/bash
# all.sh : every ADFP check in order; results in result.txt. Works only inside this directory and submits nothing.
cd "$(dirname "$0")/.." || exit 1; R=$PWD; exec > result.txt 2>&1
echo "host $(hostname) $(date)"; for t in vcs dc_shell innovus; do echo "$t $(which $t)"; done; df -h "$R" | tail -1
sha256sum cvsd_hw_team055_final_v6.tar.gz; rm -rf team055_final; tar xzf cvsd_hw_team055_final_v6.tar.gz
# 1. synthesis from RTL in the background, untouched syn.tcl
rm -rf syn; mkdir -p syn/01_RTL syn/02_SYN; cp team055_final/01_RTL/SCE.v syn/01_RTL/; cp scripts/{syn.tcl,SCE_dc.sdc,flist.sv} syn/02_SYN/; cp -r kit/sram_* syn/
( cd syn/02_SYN; dc_shell -f syn.tcl > dc.log 2>&1; echo "dc rc $?" > DONE ) & dc=$!
# 2. restore the database and regenerate all reports
rm -rf apr; mkdir apr; cp -r team055_final/04_APR scripts/regen.tcl apr/; ( cd apr; innovus -no_gui -files regen.tcl -log inn.log > inn.out 2>&1; echo "innovus rc $? $(grep -c '^V6_REGEN_DONE' inn.out)" )
( cd apr/regen; for f in SCE_postRoute SCE_postRoute_hold; do gzip -dc timingReports/$f.summary.gz | grep -E 'WNS|TNS|Violating'; done
  grep -iE 'No DRC|No Violations|no problems|violat' SCE.geom.rpt SCE.conn.rpt SCE.antenna.rpt min_pulse_width.rpt clock_checks.rpt; grep 'Total area of Core' summaryReport.rpt
  for f in SCE_pr.v SCE_pr.sdf; do s="/^\/\//d;/(DATE /d;/(VERSION /d;/(PROGRAM /d;/^#/d"; cmp <(sed "$s" $f) <(sed "$s" "$R/team055_final/05_POST/$f") && echo "$f same as submitted (headers ignored)"; done )
# 3. simulations of the package, then post-layout again with the regenerated netlist and SDF
for s in 01_RTL 03_GATE 05_POST; do bash scripts/sim.sh $s; done; bash scripts/sim.sh 05_POST "$R/apr/regen"
echo "SIMS_DONE $(date)"
# 4. compare the resynthesised netlist
wait $dc; cat syn/02_SYN/DONE; n=syn/02_SYN/Netlist; r=syn/02_SYN/Report
cmp <(grep -v '^//' $n/SCE_syn.v) <(grep -v '^//' team055_final/03_GATE/SCE_syn.v) && echo "SCE_syn.v same as submitted (header ignored)"
for v in max min; do echo "timing_$v $(grep -m1 slack $r/SCE_syn.timing_$v) violated $(grep -c VIOL $r/SCE_syn.timing_$v)"; done; grep 'Total cell area' $r/SCE_syn.area team055_final/02_SYN/SCE_syn.area
echo "ALL_DONE $(date)"
