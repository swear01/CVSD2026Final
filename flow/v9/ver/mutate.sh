#!/bin/bash
# mutate.sh: does the bench see bugs? Each mutation of mutate.py runs on 60 corpus images + 24 protocol runs + targets/ (f4675 = the only known image for viol_g_tie). Known survivors, redundant as far as we know: join_left join_keep seam_count replay_idle nodp_idle evw_cold edge_wait cold_ghv cold_igrp; every other line must be KILLED.
here=$(cd "$(dirname "$(readlink -f "$0")")" && pwd); R=$(cd $here/../../.. && pwd); S=${SCRATCH:-/var/tmp/v7ver}; W=$S/run/mut.$(date +%m%d_%H%M%S); mkdir -p $W/rtl $W/m $W/new; export here W
for f in ${RTL:-$(python3 -I $here/rtlfiles.py $R/v7/rtl)}; do cp $f $W/rtl/; done; chmod u+w $W/rtl/*
python3 -I $here/mklist.py $S $R/00_TB/PATTERN 5 quick $W; { grep -hE '/(directed|strip)/' $W/list.base; awk '$3==0' $W/list.base | grep -vE '/(directed|strip)/' | head -60; awk '$3!=0' $W/list.base | head -24; ls $S/targets/*.raw | grep -v /H | awk '{print $1,32,0,3,1000,1,0}'; } > $W/list
# lines that fail on the unmodified RTL would count as false kills: drop them (split in J processes), and say so
B=$(RTL="$(echo $W/rtl/*)" $here/build.sh base) || exit 1; split -n r/${J:-6} $W/list $W/bl.; ls $W/bl.* | xargs -P ${J:-6} -I{} bash -c "cd $W; $B/simv -no_save +LIST={} > {}.log 2>&1"
grep -h '^RUN' $W/bl.*.log | grep PASS | awk '{print $2,$3,$4,$5,$6,$7,$8}' > $W/list; echo "baseline: $(grep -h '^RUN' $W/bl.*.log | grep -c FAIL) failing runs dropped, $(wc -l < $W/list) kept"
awk '$3==0' $W/list | head -16 > $W/list.i     # survivors of the plain runs get a second chance with false violations and delayed replays (+INJ)
one() { n=$1; m=base; [ $n = bug6 ] && m=rnd; D=$(RTL="$(echo $W/m/$n/*)" $here/build.sh $m 2> $W/$n.b) || { echo "$n BUILD FAIL"; return; }
  l=$W/list; [ $n = bug7 ] && l=$W/list.rst   # reset cases
  cd $W; k=$(timeout 1200 $D/simv -no_save +MAXC=250000 +LIST=$l 2>&1 | tee $W/$n.log | grep -m1 -E '^RUN.*FAIL|[Aa]ssertion' )
  [ -n "$k" ] || k=$(timeout 600 $D/simv -no_save +INJ +MAXC=400000 +LIST=$W/list.i 2>&1 | tee $W/$n.log | grep -m1 -E '^RUN.*FAIL|[Aa]ssertion' )
  if [ -n "$k" ]; then echo "$n KILLED after $(grep -c ^RUN $W/$n.log) runs: $(echo $k | grep -oE 'FAIL[^ ]*' | head -1) $(grep -m1 -E '^  (INT|X|STATE|PROTO)' $W/$n.log | cut -c1-90)"; else echo "$n SURVIVED"; fi; }
export -f one; python3 -I $here/mutate.py $W/rtl $W/m | grep -E "${ONLY:-.}" | xargs -P ${J:-6} -I{} bash -c 'one {}' | tee $W/result; echo "killed $(grep -c KILLED $W/result) survived $(grep -c SURVIVED $W/result)   $W"
