#!/bin/bash
# usage: [FAST=1] [HOSTS="host4 host3 host1"] tools/synbatch.sh TAG:CYCLE[:RTL] ...   one tools/syn.sh per variant, all at once,
# each on the host with the lowest (1-min load + CORES per job already placed there; unreachable hosts skipped); prints area / WNS / violations / minutes per variant.
set -u
D=$(cd "$(dirname "$0")" && pwd); L=${LOGDIR:-/tmp}/synbatch_$$; mkdir -p $L
H=(${HOSTS:-host4 host3 host1}); S=()
for h in "${H[@]}"; do S+=($(timeout 10 ssh -o BatchMode=yes $h 'cut -d" " -f1 /proc/loadavg' 2>/dev/null || echo 999)); done
[ -n "$(printf '%s\n' "${@%%:*}" | sort | uniq -d)" ] && { echo "duplicate TAG" >&2; exit 1; }
for v in "$@"; do
  IFS=: read T C R <<< "$v"
  b=-1; for i in "${!H[@]}"; do [ "${S[$i]}" = 999 ] && continue; [ $b -lt 0 ] && { b=$i; continue; }; awk "BEGIN{exit !(${S[$i]} < ${S[$b]})}" && b=$i; done
  [ $b -lt 0 ] && { echo "no reachable host in ${H[*]}" >&2; exit 1; }
  S[$b]=$(awk "BEGIN{print ${S[$b]} + ${CORES:-8}}"); echo "$T -> ${H[$b]}"
  ( t0=$(date +%s); RH=${H[$b]} TAG=$T CYCLE=$C RTL=$R timeout $(( ${TMO:-3600} + 600 )) bash $D/syn.sh > $L/$T.txt 2>&1; echo "min=$(( ($(date +%s)-t0)/60 ))" >> $L/$T.txt ) &
done
wait
F=$D/..
for v in "$@"; do T=${v%%:*}; E=$F/02_SYN/out_$T/Report/SCE_syn.endpoints
  echo "== $T $(cut -d' ' -f1 $F/02_SYN/out_$T/MODE 2>/dev/null) area $(grep -h 'Total cell area' $F/02_SYN/out_$T/Report/SCE_syn.area 2>/dev/null | awk '{print $4}') wns $(awk '/^[^ ].*\// && NF>=4 {v=$NF; if (v ~ /VIOLATED/) v=$(NF-1); print v}' $E 2>/dev/null | sort -g | head -1) viol $(grep -c VIOLATED $E 2>/dev/null) $(grep -h -E 'dead run|min=' $L/$T.txt | tr '\n' ' ')"
done
