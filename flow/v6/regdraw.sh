# regdraw.sh "SEEDS" THR N TAG:HOST... : register + reclaim each netlist here, then draw it with the given seeds (cull at THR)
seeds=$1; thr=$2; n=$3; shift 3; cd /var/tmp/v5; mkdir -p in
for x in "$@"; do t=${x%%:*}; src=${x#*:}
 if [ ! -d ~/.local/state/r1540x/w1-exec/dbt100/oc_v5${t}_qf ]; then
  rsync -a -R $src:/var/tmp/v5/dc/./$t/01_RTL $src:/var/tmp/v5/dc/./$t/02_SYN/{Netlist,Report,syn.tcl,SCE_dc.sdc} in/ 2>/dev/null
  bash reg.sh $t /var/tmp/v5/in > reg_$t.log 2>&1 || { echo "$(hostname -s) $t REG FAILED $(tail -1 reg_$t.log | cut -c1-120)"; continue; }
  echo "$(hostname -s) $t registered $(grep -hE 'ACTUAL_OPT|FIT' reg_$t.log | tail -1 | cut -c1-100)"; fi
 q=""; for s in $seeds; do q="$q $t:$s"; done; bash batch.sh $n $thr $q & done; wait
