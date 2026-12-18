#!/bin/bash
# usage: run_case.sh LAYER(rtl|postmax|postmin) CASEDIR TAG [plusargs...]    (CASEDIR has in.dat gold.dat meta). PER default 1.6 (post) / 10 (rtl).
# Log is awk-filtered: timing-violation records capped at 100, total counted -> disk-safe. Result line appended to res/summary.tsv.
LAYER=$1; CD=$(readlink -f $2); TAG=$3; shift 3
E=/var/tmp/adv231/env; R=/var/tmp/adv231/res; mkdir -p $R /var/tmp/adv231/run/$LAYER-$TAG; cd /var/tmp/adv231/run/$LAYER-$TAG || exit 1
source /path/to/tools/vcs.sh cur >/dev/null 2>&1
SEAM=$(sed -n 's/.*seam=\([0-9]*\).*/\1/p' $CD/meta); STALL=$(sed -n 's/.*stall=\([0-9]*\).*/\1/p' $CD/meta)
STALL=${STALLOV:-$STALL}
PER=1.6; [ $LAYER = rtl ] && PER=10.0
for a in "$@"; do case $a in +PER=*) PER=${a#+PER=};; esac; done
TMO=${TMO:-14400}
timeout -k 300 $TMO $E/build/simv_$LAYER +IN=$CD/in.dat +GOLD=$CD/gold.dat +SEAM=$SEAM +STALL=$STALL +PER=$PER +TAG=$TAG +MAXCYC=${MAXCYC:-400000} "$@" 2>&1 | \
 awk -v per=$PER 'BEGIN{lim=4*per*1000+1100} /Timing violation/{n++; pend=1; if(n<=100)print; next} pend{ if(match($0,/:[0-9]+/)){t=substr($0,RSTART+1,RLENGTH-1)+0; if(t>lim)late++} pend=0; if(n<=100)print; next} {print} END{print "TCHK_TOTAL " n+0 " TCHK_AFTER_RESET " late+0}' > $R/$LAYER.$TAG.log
RES=$(grep -h ADV_RESULT $R/$LAYER.$TAG.log | tail -1); TC=$(grep -h TCHK_TOTAL $R/$LAYER.$TAG.log | tail -1)
printf '%s\t%s\t%s\t%s\n' $LAYER $TAG "$RES" "$TC" >> $R/summary.tsv
