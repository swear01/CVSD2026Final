#!/bin/bash
# reset.sh RTLDIR [v71|v72b]   aborted run + complete run after a one-edge reset (sw: every FSM state; 23: drain, 2 and 3 edges; rp: around a replay). exit 0 = all passed and really run
#   lists in $S/run/resetset, positions are "offset after the N-th entry into state S", so they follow the timing of the RTL. The rp lists need replays at the same passes: v71 or v72b (cold start + rules)
#   env MODE=base|rnd|xprop (X-accurate, all registers and memories random at power-on, pessimistic X), J=4 jobs, SCRATCH=dir for build and logs, LISTS
here=$(cd "$(dirname "$(readlink -f "$0")")" && pwd); D=$(readlink -f "$1") || exit 2; k=${2:-v72b}; L=${LISTS:-/var/tmp/v7ver/run/resetset}; export SCRATCH=${SCRATCH:-/var/tmp/v7ver}
B=$(RTL="$(echo $D/*.v)" $here/build.sh ${MODE:-base} | tail -1); [ -x "$B/simv" ] || { echo "build failed"; exit 1; }; O=$SCRATCH/run/reset.$(date +%m%d_%H%M%S).$$; mkdir -p $O; bad=0; echo "RTL $(cat $D/*.v | md5sum | cut -c1-8)  logs $O  mode ${MODE:-base}"
ls $L/sw.* $L/rp.$k.* | xargs -P ${J:-4} -I{} bash -c 'timeout 6000 '$B'/simv -no_save +vcs+initreg+${IR:-4711} +MAXC=400000 +LIST={} 2>&1 | grep -av "^SEAM " | head -c 40000000 > '$O'/$(basename {}).o'
for p in sw.r3a2.1 sw.r3a2.23 rp.$k; do w=$(cat $L/$p.* | wc -l); cat $O/$p.*.o | grep '^RUN' > $O/$p; n=$(grep -c . $O/$p); f=$(grep -c FAIL $O/$p); echo "$p: complete runs passed $(grep -c 'PASS cyc' $O/$p) of $((w/2)), failed lines $f, lines $n of $w"; [ $f = 0 ] && [ $n = $w ] || bad=1; grep -B1 FAIL $O/$p | head -6 | cut -c1-200; done
r=$(cat $O/rp.$k.*.o | awk '/^EVT replay_no/{n+=$3} END{print n+0}'); echo "replays in the rp runs: $r"; [ $r -gt 0 ] || bad=1; [ $bad = 0 ] && echo "RESET PASS" || echo "RESET FAIL"; exit $bad
