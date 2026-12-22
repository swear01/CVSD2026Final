#!/bin/bash
# table.sh CHECKDIR RUNDIR rN PERIOD CLOSE : the one-screen summary
cd "$1" || exit 1; R=$2; r=$3; P=$4; c=$5; o=$R/out; bad=""
ok() { if [ "$2" = 1 ]; then printf '%-22s ok    %s\n' "$1" "$3"; else printf '%-22s FAIL  %s\n' "$1" "$3"; bad="$bad [$1]"; fi; }
t() { grep -qE "$2" "$1" 2> /dev/null && echo 1 || echo 0; }
echo "v7 checks of $(basename "$R") on $(hostname), $(date '+%F %T')   $([[ "$R" == *_fix[0-9] ]] && echo "REPAIRED LAYOUT, spots: $(grep -h '^V7 ICVFIX.*->' "$R/apr.out" | wc -l), antenna pins repaired: $(cat "${1%_check}"_fix*/apr.out | grep -hoE '^V7 ANT start [0-9]+' | awk '{s+=$4} END{print s+0}')")"
a=$(grep 'Total area of Chip' $o/summaryReport.rpt | grep -oE '[0-9]+\.[0-9]+'); echo "die area               $a um2   rows $(grep -hE '^V7 DIE' "$R/apr.out" "$(dirname "$R")"/$(basename "$1" _check)/apr.out 2> /dev/null | head -1 | grep -oE 'rows [0-9]+ [0-9]+' | cut -d' ' -f2-)"
s=$(grep '^V7 SIGN period' "$R/apr.out" | tail -1); set -- $(echo "$s" | awk '{print $4,$8,$10}'); ok "STA at ${1:-?}" "$(awk "BEGIN{print (\"${2:-}\"!=\"\" && ${2:--1}>=0 && ${3:--1}>=0)}")" "setup ${2:-?}  hold ${3:-?} ns"
ok "smallest period" "$([ -n "$c" ] && echo 1 || echo 0)" "${c:-none up to 2.00} ns  $(grep "^V7 PERIOD $c " "$R/apr.out" | tail -1 | cut -d' ' -f4-)"
ok "pulse width, period" "$([ "$(t $o/min_pulse_width.rpt 'No violating Checks')" = 1 ] && [ "$(grep -cE 'No (paths|violating)' $o/clock_checks.rpt)" = 2 ] && echo 1 || echo 0)" "Innovus checks at sign-off"
ok "pulse at ${P:-?}" "$(t pulse/pulse.out "^V7 PULSECHK ${P:-none} clean")" "Innovus pulse width and period checks at the simulation period$([ -n "$c" ] && [ "$P" != "$c" ] && echo ", $c was not clean")"
ok "Innovus DRC" "$(t $o/SCE.geom.rpt 'No DRC violations were found')" "$(grep -oE 'Total Violations : [0-9]+' $o/SCE.geom.rpt || echo 0)"
ok "Innovus connectivity" "$(t $o/SCE.conn.rpt 'Found no problems or warnings')" ""
ok "antenna" "$(t $o/SCE.antenna.rpt 'No Violations Found')" "$(grep -iE 'Total number' $o/SCE.antenna.rpt | tail -1)"
ok "ICV DRC" "$(t $r/drc/summary.txt 'RESULTS: CLEAN')" "$(sed 1d $r/drc/summary.txt | tr '\n' ';' | cut -c1-70) $([ -s $r/drc/SCE.RESULTS ] || echo 'no result, see icv.log')"
l=$(grep -cE '^ +0 Unmatched (schematic|layout) (instance|net|port) *$' $r/lvs/summary.txt); m=$(grep -oE '[0-9]+ Matched instances' $r/lvs/summary.txt | cut -d' ' -f1)
ok "ICV LVS" "$([ "$l" = 6 ] && [ "$(t $r/lvs/summary.txt 'Compare Result: PASS|SRAM-only classification PASS')" = 1 ] && echo 1 || echo 0)" "raw $(grep -oE 'Compare Result: [A-Z]+' $r/lvs/summary.txt | cut -d' ' -f3); $l of 6 mismatch counts are 0; ${m:-?} cells; $(grep -oE 'SRAM-only classification (PASS|FAIL.{0,40})' $r/lvs/summary.txt)"
ok "SRAM overlap, netlist" "$([ "$(t audit.txt '^overlap_pairs 0 ')" = 1 ] && [ "$(grep -c 'empty=0 pinless=0' audit.txt)" = 2 ] && [ "$(t audit.txt 'incomplete_masters=0 partial_or_empty_instances=[0-9]+')" = 1 ] && echo 1 || echo 0)" "$(grep -oE 'min_gap_um [0-9.]+' audit.txt); X self-loops to look at: $(grep -c SELFLOOP audit.txt)"
ok "clock pair rule" "$(t rules.txt '^CLKCHECK PASS')" "$(grep -h '^V7 CLKCHECK' rules.txt | cut -d' ' -f3-) $(grep -h ' BAD ' rules.txt | head -2 | tr '\n' ';')"
ok "no dummy load" "$(t rules.txt ' cells, 0 without a load')" ""
ok "power 2 um" "$(t rules.txt '^power: .*-> ok')" ""
ok "target slack removed" "$(t rules.txt '^target slacks left in the database: 0')" ""
echo "post-layout simulation at ${P:-(not run: no period)} ns$([ -n "$c" ] && [ "$P" != "$c" ] && echo '  (not the swept period: set by hand or raised by the pulse check)')"
for p in 0 1 2 3 4 5; do z=""; g=1; for u in 10ps 1ps; do x=$(grep -E "^post T=$P $u PAT$p " sims.txt 2> /dev/null | tail -1); y=$(echo "$x" | grep -oE 'Cycle: [0-9]+' | cut -d' ' -f2); w=$(echo "$x" | grep -oE 'PASS|FAIL' | head -1); v=$(echo "$x" | grep -oE 'tchk [0-9]+' | cut -d' ' -f2)
  echo "$x" | grep -qE 'PASS!.* tchk 0 sdferr 0 err 0$' && grep -hqE 'Doing SDF annotation.*Done' sim_$u/05_POST/p$p/{comp,sim}.log 2> /dev/null || g=0; z="$z  $u ${w:-no result} ${y:--} cycles, ${v:--} timing viol."; [ $u = 10ps ] && echo "$p $y" >> .cyc; done
  ok "  PAT$p" $g "$z"; done
q=$(awk '$1==2||$1==5{s+=$2;n++} END{if(n==2)print s}' .cyc 2> /dev/null); rm -f .cyc; [ -n "$q" ] && awk "BEGIN{printf \"PAT2+PAT5: %d cycles x %s ns = %.2f ns; x area = %.5e\n\",$q,$P,$q*$P,$q*$P*$a}"
if [ -z "$bad" ]; then echo "VERDICT: ALL OK"; else echo "VERDICT: NOT OK:$bad"; fi
