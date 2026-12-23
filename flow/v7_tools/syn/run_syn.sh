#!/bin/bash
# run_syn.sh <SCE.v | filelist.f> <period ns> <tag>
#   env: HOST (default local)  QUICK RETIME UNC CG RT_ITERS CRIT CRIT0 MAXCORES (see syn_v7.tcl)  WAIT=1 blocks until done (single wait)
# Result on HOST: ${SCRATCH:-/var/tmp/v7}/syn/<tag>/02_SYN/{Netlist,Report,summary.txt,DONE}
set -eo pipefail
here=$(cd "$(dirname "$0")" && pwd); V7DIR=$(cd "$here/../.." && pwd)
rtl=$(readlink -f "$1"); per=$2; tag=$3; [ -n "$tag" ] || { echo "usage: $0 rtl period tag"; exit 2; }
HOST=${HOST:-$(hostname -s)}; S=${SCRATCH:-/var/tmp/v7}; W=$S/syn/$tag
sh_() { if [ "$HOST" = "$(hostname -s)" ]; then bash -c "$1"; else ssh -o BatchMode=yes "$HOST" "$1"; fi; }
sh_ "test ! -e $W || { echo $W exists; exit 3; }"
st=$(mktemp -d /var/tmp/v7stage.XXXX); trap 'rm -rf $st' EXIT; mkdir -p $st/01_RTL $st/02_SYN
if [[ $rtl == *.f ]]; then while read -r f; do [ -n "$f" ] || continue; cp "$f" $st/01_RTL/; echo "\`include \"../01_RTL/$(basename $f)\"" >> $st/02_SYN/flist.sv; done < "$rtl"
else cp "$rtl" $st/01_RTL/SCE.v; echo '`include "../01_RTL/SCE.v"' > $st/02_SYN/flist.sv; fi
sed -E "s/^(set CYCLE +)[0-9.]+/\1$per/" $here/SCE_dc.sdc > $st/02_SYN/SCE_dc.sdc
cp $here/syn_v7.tcl $here/summarize.sh $st/02_SYN/
if [ "${TAFORM:-0}" = 1 ]; then  # submission form: TA syn.tcl with only the modifiable region filled in (packaging session's generator)
 a=(); for k in HIER QUICK RETIME UNC CG RT_ITERS CRIT CRIT0 MAXCORES ICGE NOMERGE BLKGRP; do [ -n "${!k:-}" ] && a+=("$k=${!k}"); done
 python3 $V7DIR/v7/flow_pack/syn/mksyn.py $st/ta $per "${a[@]}" || exit 4
 [ -f $st/01_RTL/SCE.v ] || { echo "TAFORM needs one SCE.v"; exit 4; }
 cp $st/ta/{syn.tcl,SCE_dc.sdc,flist.sv} $st/02_SYN/; cp $st/ta/syn.tcl $st/02_SYN/syn_v7.tcl; rm -r $st/ta; fi
[ -z "${ICGE:-}" ] || [ "${TAFORM:-0}" = 1 ] || { echo "ICGE works only with TAFORM=1"; exit 4; }
KV=""; for k in TAFORM HIER QUICK RETIME UNC CG RT_ITERS CRIT CRIT0 MAXCORES ICGE NOMERGE NSRAM BLKGRP; do [ -n "${!k:-}" ] && KV="$KV $k='${!k}'"; done
cat > $st/02_SYN/go.sh <<G
cd $W/02_SYN; export TMPDIR=$W/tmp SNPSLMD_QUEUE=true; mkdir -p \$TMPDIR; source /path/to/tools/synthesis.sh cur >/dev/null 2>&1
s=\$(date +%s); env $KV nice -n 5 dc_shell -f syn_v7.tcl > dc.log 2>&1; rc=\$?
echo "rc \$rc wall \$((\$(date +%s)-s))s host \$(hostname -s) knobs:$KV period $per" > DONE; bash summarize.sh > summary.txt 2>&1
G
sh_ "mkdir -p $S/syn"
if [ "$HOST" = "$(hostname -s)" ]; then cp -r $st $W; else rsync -a $st/ $HOST:$W/; fi
sh_ "cd $W && ln -sfn $V7DIR/sram_1024x8_t13 . && ln -sfn $V7DIR/sram_8192x8_t13 . && cd 02_SYN && for d in slow fast typical; do ln -sfn /path/to/cell_library/SynopsysDC/db/\$d.db .; done; setsid nohup bash go.sh >/dev/null 2>&1 </dev/null & echo started $tag on $HOST: $W knobs:$KV"
if [ "${WAIT:-0}" = 1 ]; then until sh_ "test -s $W/02_SYN/summary.txt"; do sleep 120; done; sh_ "cat $W/02_SYN/DONE $W/02_SYN/summary.txt"; fi
