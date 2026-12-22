#!/bin/bash
# RTL PAT0-5 with the compare check for each variant, then synthesis of those that pass; prints one summary at the end
cd /var/tmp/v5
V="$*"
for k in $V; do bash run.sh SCE_v6chk$k.v v6chk$k > rtl_v6_$k.txt 2>&1 & done; wait
gold="18464 24166 42894 24325 40085 47132"; ok=
for k in $V; do f=rtl_v6_$k.txt; n=$(grep -c 'PASS!' $f); g=0; for c in $gold; do grep -qw $c $f && g=$((g+1)); done; mm=$(cat rtl/v6chk$k/01_RTL/p*/sim.log | grep "^SM " | grep -vcE "c=[12] "); echo "rtl v6_$k pass $n/6 cycles $g/6 SM lines after reset or mismatches $mm"; [ $n$g$mm = 660 ] && ok="$ok $k"; done
[ -z "$ok" ] && { echo "RTL FAILED"; tail -n 12 rtl_v6_e*.txt; exit 1; }
for k in $ok; do bash dcgo2.sh SCE_v6_$k.v "h${k}u33 0.33 none" "h${k}u30c40 0.30 cr0.40" > /dev/null; done
sleep 60; while pgrep -f "[a]uto.sh h${ok# }u" > /dev/null; do sleep 60; done
for k in $ok; do cat auto_SCE_v6_$k.v.log; done #.v.log
