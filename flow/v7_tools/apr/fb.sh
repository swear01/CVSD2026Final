#!/bin/bash
# fb.sh <host:netlist> <tag> <rows r77,77> <Popt>   layout optimised at Popt, then sign-off with all six patterns at the smallest period that closes (V7 CLOSE).
#   Run as one background job. Other knobs (MACMAP OUTINS EARLY LOOPS ...) pass to run_apr.sh. RESUME=1 skips the layout.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd); net=$1; t=$2; rows=$3; P=$4; HOST=${HOST:-host2}; D=/var/tmp/v7/apr/$t
r() { ssh -o BatchMode=yes $HOST "$1" 2> >(grep -v locale >&2); }
[ "${RESUME:-0}" = 1 ] || HOST=$HOST CPUS=${CPUS:-4} LOOPS=${LOOPS:-2} MACMAP=${MACMAP-$here/../scratch_fp/maps/ring.map} bash $here/run_apr.sh $net $P $rows $t || exit 3
r "until [ -s $D/RC ]; do sleep 10; done; cat $D/TIMES; grep -E '^V7 (DIE|G|DUTY (start|end)|EARLY|OUTINS|REALP|DRC|LOOP|SIGN|PERIOD|CLOSE|DONE)' $D/apr.out | cut -c1-230; cd $here/../..; python3 -I v7/apr/area.py $D/netlist.v $D/out/st_pr.v"
c=$(r "awk '/^V7 CLOSE/{print \$3}' $D/apr.out"); [ -n "$c" ] || { echo "FB $t: no closing period up to 2.00"; exit 4; }
echo "FB $t closes at $c"; r "cd $here/../..; P=$c SIMJ=${SIMJ:-3} NSRAM=${NSRAM:-32} bash v7/apr/run_sign.sh $t 0 1 2 3 4 5; grep -A9 '^M1.S.3 : ' /var/tmp/v7/sign/$t/drc/SCE.LAYOUT_ERRORS | head -3; awk '/^SCE  *\\(/{print}' /var/tmp/v7/sign/$t/drc/SCE.LAYOUT_ERRORS | head"
