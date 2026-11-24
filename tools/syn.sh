#!/bin/bash
# usage: CYCLE=4 TAG=x [FAST=1] [CORES=8] [RTL=variant.v] [RH=host] tools/syn.sh   DC synthesis of final/01_RTL/SCE.v on a lab server (host3 has DC + the CBDK db).
# Runs in $RH:cvsd_final/$TAG/02_SYN, copies Report/ + dc.log back to final/02_SYN/out_$TAG/ (netlist stays remote unless GET=1).
set -e
RH=${RH:-host3}; F=$(cd "$(dirname "$0")/.." && pwd); TAG=${TAG:-s$$}; CYCLE=${CYCLE:-10}
ssh -o BatchMode=yes $RH "mkdir -p cvsd_final/$TAG"; rsync -a --delete --exclude '*.fsdb' --exclude 'materials' --exclude 'out_*' --exclude 'exp' --exclude '*.log' "$F/" $RH:cvsd_final/$TAG/
[ -n "${RTL:-}" ] && rsync -a "$RTL" $RH:cvsd_final/$TAG/01_RTL/SCE.v
ssh -o BatchMode=yes -o ServerAliveInterval=60 $RH "cd cvsd_final/$TAG/02_SYN && source /path/to/tools/synthesis.sh >/dev/null 2>&1 && CYCLE=$CYCLE EXTRA_SDC=${EXTRA_SDC:-} FAST=${FAST:-} CORES=${CORES:-8} timeout ${TMO:-3600} dc_shell -f syn.tcl > dc.log 2>&1; grep -E 'Total cell area|Combinational area|Noncombinational|Macro/Black Box' Report/SCE_syn.area | head -8; grep -q '^FAST: dead run' dc.log && echo 'FAST dead run (first compile >0.20 ns off): not a deliverable' || true"
mkdir -p "$F/02_SYN/out_$TAG"; echo "host=$RH CYCLE=$CYCLE FAST=${FAST:-0} CORES=${CORES:-8} RTL=${RTL:-01_RTL/SCE.v}" > "$F/02_SYN/out_$TAG/MODE"; rsync -a $RH:cvsd_final/$TAG/02_SYN/Report $RH:cvsd_final/$TAG/02_SYN/dc.log "$F/02_SYN/out_$TAG/"
[ -n "$GET" ] && rsync -a $RH:cvsd_final/$TAG/02_SYN/Netlist "$F/02_SYN/out_$TAG/" || true
