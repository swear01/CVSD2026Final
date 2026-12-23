#!/bin/bash
# run_apr.sh <netlist.v | host:path> <P ns> <u0.78|r64,64> <tag>     P = simulation period; the optimiser SDC has CYCLE P+0.08 (OPTC=)
#   env: HOST CPUS(8) FROM RUN STOP and the knobs in apr_v7.tcl (NCOL NROW PINCH MACMAP PMD CTS* OUTINS EARLY DTGT STS R2OADJ LOOPS); SIGC (2.90)
# Result on HOST: /var/tmp/v7/apr/<tag>/{apr.out,apr.log,out/,DBS/,TIMES,RC}
set -eo pipefail
here=$(cd "$(dirname "$0")" && pwd); V7DIR=$(cd "$here/../.." && pwd)
net=$1; case $net in *:*) net=$(mktemp /var/tmp/v7net.XXXX); scp -q "$1" $net; trap 'rm -f $net' EXIT; test -s $net;; *) net=$(readlink -f "$net");; esac; P=$2; die=$3; tag=$4; [ -n "$tag" ] || { sed -n 2,4p "$0"; exit 2; }
HOST=${HOST:-$(hostname -s)}; S=${SCRATCH:-/var/tmp/v7}; W=${RUN:-$S/apr/$tag}; CPUS=${CPUS:-8}; FROM=${FROM:-fp}; OPTC=${OPTC:-$(awk "BEGIN{printf \"%.3f\",$P+0.08}")}
sh_() { if [ "$HOST" = "$(hostname -s)" ]; then bash -c "$1"; else ssh -o BatchMode=yes "$HOST" "$1" 2> >(grep -v 'locale' >&2); fi; }
if [ "$FROM" = fp ]; then sh_ "test ! -e $W" || { echo "$W exists"; exit 3; }; fi
st=$(mktemp -d /var/tmp/v7stage.XXXX); case $net in /var/tmp/v7net.*) x=$net;; *) x=;; esac; trap 'rm -rf $st $x' EXIT
cp $here/{apr_v7,finish,qnfix,duty,icvfix,spot,antfix,longslew,longnet,omchk}.tcl $here/mmmc.view $here/qarc.py $here/inputs/sram_1024x8_t13_v3.vclef $st/; [ "$FROM" = fp ] && cp "$net" $st/netlist.v
sed -E "s/^set CYCLE [0-9.]+/set CYCLE $OPTC/" $here/SCE_apr.sdc > $st/SCE_apr.sdc; sed -E "s/^set CYCLE [0-9.]+/set CYCLE ${SIGC:-2.90}/" $here/SCE_apr.sdc > $st/SCE_sign.sdc
case $die in u*) E="UTIL=${die#u}";; r*) E="ROWS=${die#r}";; *) echo "bad die $die"; exit 2;; esac
for k in NCOL NROW PX YS CL CTU PINCH MACMAP PMD CTSLT CTSTT CTSFO OUTINS EARLY DTGT DTIME DR2R DTBO STS R2OADJ R2OEFF POSTP XY RETAP BOX ANTF POSTDUTY CKKEEP FAILSTOP PD_DTGT PD_DR2R DUTYMODE PAIR PAIRLEAF CKLOCK ATP SLOTX SLOTROWS PRESTS PREIN PREICG ICGW SQADJ SRAMEARLY ICGLOW CTSSKEW CCFULL CCSKEW PRELATE POKEEP QCAP QWEIGHT FLIP1ST LONGNET FAILTNS LOOPS STOP; do [ -n "${!k:-}" ] && E="$E $k='${!k}'"; done
cat > $st/go.sh <<G
cd $W; export TMPDIR=$W/tmp; mkdir -p tmp out DBS; rm -f RC
for f in apr.log apr.logv apr.out; do [ -e \$f ] && mv \$f \$f.\$(date +%s); done   # a restart keeps the earlier logs (the clock check reads them all)
source /path/to/tools/innovus.sh cur >/dev/null 2>&1
export NET=netlist.v CPUS=$CPUS FROM=$FROM P=$P $E
echo "\$(date +%s) start \$FROM ${E//\"/} P=$P OPTC=$OPTC host \$(hostname -s)" >> TIMES
nice -n ${NICE:-5} innovus -wait ${LICWAIT:-240} -no_gui -overwrite -files apr_v7.tcl -log apr.log > apr.out 2>&1 < /dev/null; rc=\$?
echo "\$(date +%s) end rc \$rc" >> TIMES; echo \$rc > RC
G
sh_ "mkdir -p $S/apr $S/library $W; test -e $S/library/lef || cp -r ~/cvsd_final_apr/b2/library/. $S/library/"
if [ "$HOST" = "$(hostname -s)" ]; then cp -r $st/. $W/; else rsync -a $st/ $HOST:$W/ 2>/dev/null; fi
sh_ "cd $W && ln -sfn $S/library library && ln -sfn $V7DIR/sram_1024x8_t13 sram_1024x8_t13; setsid nohup bash go.sh >/dev/null 2>&1 </dev/null & echo started $tag on $HOST: $E P=$P OPTC=$OPTC cpus=$CPUS"
