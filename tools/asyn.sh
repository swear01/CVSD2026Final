#!/bin/bash
# usage: TAG=x [PERIOD=5] [RTL=path/to/SCE.v] final/tools/asyn.sh   quick DC area compile on host3 (ADFP-free CBDK tsmc13 flow of 02_SYN)
# prints the area summary; full reports stay in host3:cvsd_final/$TAG/02_SYN/Report
set -e
RH=${RH:-host3}; F=$(cd "$(dirname "$0")/.." && pwd); TAG=${TAG:?set TAG}; PERIOD=${PERIOD:-5}
[ -n "$RTL" ] && cp "$RTL" "$F/01_RTL/SCE.v.tmp_$TAG" && R=SCE.v.tmp_$TAG || R=SCE.v
ssh -o BatchMode=yes $RH "mkdir -p cvsd_final/$TAG"; rsync -a --delete --exclude '*.fsdb' --exclude 'materials' "$F/" $RH:cvsd_final/$TAG/
[ -n "$RTL" ] && rm -f "$F/01_RTL/SCE.v.tmp_$TAG"
ssh -o BatchMode=yes $RH "cd cvsd_final/$TAG/02_SYN && source /path/to/tools/synthesis.sh >/dev/null 2>&1 &&
  sed -i -e 's#/path/to/cell_library#/path/to/cell_library#' syn.tcl &&
  sed -i -e 's/set CYCLE 10/set CYCLE $PERIOD/' SCE_dc.sdc &&
  echo '\`include \"../01_RTL/$R\"' > flist.sv &&
  timeout 3000 dc_shell -f syn.tcl > dc.log 2>&1; grep -E 'Total cell area|Combinational area|Noncombinational|Macro|Buf/Inv|slack|Number of (cells|ports)' Report/SCE_syn.area | head; grep -m3 -E 'slack' Report/SCE_syn.timing_max; grep -c 'Error' dc.log"
