#!/bin/bash
# grouped.sh <commit | rtl dir | SCE.v> <period> <tag>   full DC with one path group per block, then the slack of every block pair. Waits: run it as a background job.
#   rtl dir / commit need top.v dp.v farr.v meet.v bt.v.  env: HOST(host2) MAXCORES(2) BLKGRP(1) NSRAM(32) PPG="endpoint globs"
#   Result on HOST: /var/tmp/v7/syn/<tag>/02_SYN. WNS is at 0.1 ns uncertainty. ONLY=report repeats the report of a finished tag.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd); V=$(cd "$here/.." && pwd); src=$1; p=$2; tag=$3; [ -n "$tag" ] || exit 2; export HOST=${HOST:-host2}
PPG=${PPG:-'wfn_reg* ia_reg* icen_reg* od_reg* u_dp/pu4_reg* u_dp/wm8_reg* u_dp/sr_reg* u_dp/C*low_reg* u_dp/k9_reg* u_dp/u_kg/mem_reg* u_bt/* u_meet/*'}
if [ "${ONLY:-}" != report ]; then
 t=$(mktemp -d /var/tmp/v7grp.XXXX); trap 'rm -rf $t' EXIT
 for f in top dp farr meet bt; do if [ -d "$src" ]; then cat "$src/$f.v"; elif [ -f "$src" ]; then [ $f = top ] && cat "$src"; true; else git -C $V show "$src:v7/rtl/$f.v"; fi || { echo "missing $f.v in $src"; exit 3; }; done > $t/SCE.v
 RETIME=0 UNC=0.1 BLKGRP=${BLKGRP:-1} MAXCORES=${MAXCORES:-2} NSRAM=${NSRAM:-32} bash $here/run_syn.sh $t/SCE.v $p $tag || exit 4
fi
ssh -o BatchMode=yes $HOST "cd /var/tmp/v7/syn/$tag/02_SYN || exit 5; until [ -s summary.txt ]; do sleep 5; done; cat DONE; grep -E '^V7SYN (FATAL|GROUPWNS|NOMERGE)' dc.log; grep -hE 'Total Negative|std-cell|-- max' summary.txt; grep -E '^(u_bt|u_meet|u_dp) ' summary.txt | awk '{print \"area\",\$1,\$2}'
 test -s Netlist/SCE_syn.ddc || { grep -m5 '^Error' dc.log; exit 6; }
 source /path/to/tools/synthesis.sh cur >/dev/null 2>&1; PPG='$PPG' dc_shell -f $here/blocks.tcl > blocks.log 2>&1; grep -E '^(BLK|EP)' blocks.log" 2> >(grep -v locale >&2)
