#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
o=$PWD/runs/on8710; w=$(cat "$o/work")
stage=$o/early
mkdir "$stage"
(cd "$w/pkg/chk";sha256sum -c "$o/sim/inputs.sha256")
for p in 2 5 7; do
 (
   slot=$(( p==2 ? 2 : p==5 ? 3 : 4 ))
   exec 8>"/tmp/a1_ship_slots_$(id -u)/$slot";flock -x 8
   if test -e "$o/sim/p1620/pat$p";then exit 0;fi
   rc=0
   echo "PAT$p $slot $(date -Is)"
   bash sim/sweep.sh "$p" 1620 "$w" p1620 "$stage" a14c >"$stage/pat$p.log" 2>&1 || rc=$?
   test -s "$stage/p1620/pat$p/summary.json" && test "$rc" -le 1
   if test ! -e "$o/sim/p1620/pat$p";then mv -T "$stage/p1620/pat$p" "$o/sim/p1620/pat$p";fi
   tail -2 "$stage/pat$p.log"
 ) & pids+=("$!")
done
rc=0;for pid in "${pids[@]}";do wait "$pid" ||rc=1;done;exit "$rc"
