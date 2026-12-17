#!/bin/bash
set -eo pipefail
cd "$(dirname "$0")"
o=$PWD/runs/$1$2; w=$(cat "$o/work")
design=a14c; if [[ $2 == 8650 ]];then design=v20;fi
(cd "$w";sha256sum -c "$o/written.sha256")
bash phy/check.sh "$w" "$o/phy" > "$o/physical.log" 2>&1 & a=$!
bash sim/bracket.sh "$w" "$o/sim" "$design" > "$o/sim.log" 2>&1 & b=$!
rc=0
wait "$a" || rc=$?
wait "$b" || rc=$?
tail -6 "$o/physical.log"
tail -8 "$o/sim.log"
exit "$rc"
