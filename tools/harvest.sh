#!/bin/bash
# harvest.sh STATEDIR : single collector for the APR fleet. Every 10 min, ONE ssh per APR host lists finished outputs
# of the runs named in RUNS (default: the current batches),
# (RUN/OUT with SCE.gds or out/FPGATE_FAIL; out/CTSGATE_FAIL is just logged); each new one goes through apr2post.sh (multiplexed SSH, <= 4 at a time).
# Exits after NEW (default 5) results or MAXMIN (default 90) minutes so the caller can review; re-run to continue.
# Never one poller per run: 40 per-run loops got the client IP blocked by the campus firewall (11-24).
D=$1; mkdir -p $D; touch $D/seen; cd "$(dirname "$0")/.."
N=0; T0=$(date +%s); NEW=${NEW:-5}; MAXMIN=${MAXMIN:-90}
list='cd ~/cvsd_final_apr/b9; for d in ${RUNS:-V20* R18i R18m T19f}; do for o in $d/out $d/outR* $d/outH* $d/outM* $d/outL*; do [ -e $o/SCE.gds ] && echo ${o#*/} $d; done; [ -e $d/out/FPGATE_FAIL ] && echo out $d; [ -e $d/out/CTSGATE_FAIL ] && echo CTSFAIL_$(cat $d/out/CTSGATE_FAIL) $d; done 2>/dev/null'
list="RUNS='${RUNS:-V20* R18i R18m T19f}'; $list"   # RUNS must reach the remote shell (it was silently ignored before 11-24 14:10)
while :; do
  for h in ${HOSTS:-host6 host4}; do
    timeout 120 ssh -o BatchMode=yes $h "$list" 2>/dev/null | { while read o r; do
      k="$h $r $o"; grep -qxF "$k" $D/seen && continue; echo "$k" >> $D/seen
      case $o in CTSFAIL_*) echo "== $r CTSGATE FAIL WNS ${o#CTSFAIL_} ($h)" >> $D/new.txt; continue;; esac
      case $r in [A-Z]181*) p=1.81;; [A-Z]182*) p=1.82;; *) p=1.80;; esac
      while [ $(jobs -r | wc -l) -ge 4 ]; do sleep 20; done
      ( AH=$h PER=$p timeout 5400 bash tools/apr2post.sh $r $o > $D/res_${r}_$o.txt 2>&1; echo "== $r $o ($h, $p)"; cat $D/res_${r}_$o.txt ) >> $D/new.txt &
    done; wait; }
  done
  wait
  N=$(grep -c "^== " $D/new.txt 2>/dev/null); [ "${N:-0}" -ge $NEW ] && break
  [ $(( ($(date +%s)-T0)/60 )) -ge $MAXMIN ] && break
  sleep 600
done
cat $D/new.txt; cat $D/new.txt >> $D/all.txt; rm -f $D/new.txt
