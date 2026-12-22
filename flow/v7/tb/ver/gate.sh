#!/bin/bash
# gate.sh NETLIST [SDF PERIOD]   gate-level run of a flat-top netlist (DC or APR). All flip-flops and memories start at X, as in the official simulation.
#   without SDF: zero delay, timing checks off: finds X hangs and mapping errors only.   with SDF: +maxdelays, timing checks on, input delay 1 ns, 1 ps resolution.
#   N=8 runs, J=6 jobs. The model/macro compare runs here too; logs are capped at 20 MB each.
here=$(cd "$(dirname "$(readlink -f "$0")")" && pwd); R=$(cd $here/../../.. && pwd); S=${SCRATCH:-/var/tmp/v7ver}; export NETLIST=$(readlink -f $1); [ -n "$2" ] && { export SDF=$(readlink -f $2); PER=${3:?period}; }
W=$S/run/gate.$(date +%m%d_%H%M%S); mkdir -p $W; D=$($here/build.sh gate) || exit 1; P=$R/00_TB/PATTERN
{ echo "$P/IMG00_in.dat 32 0 3 1000 1 0"; echo "$P/IMG01_in.dat 32 0 3 1000 1 0"; echo "$P/IMG00_in.dat 8 0 3 1000 1 0"; echo "$P/IMG01_in.dat 25 2 3 1000 7 0"; ls $S/corpus/*.raw | shuf -n $((${N:-8}-4)) --random-source=$S/corpus.list | awk '{print $1,32,0,3,1000,1,0}'; } > $W/all
split -l 1 -a 3 $W/all $W/part.gate.        # a fresh process per run: every run starts from X
for l in $W/part.gate.*; do echo "cd $W; timeout 7000 $D/simv -no_save ${PER:+ +PERIOD=$PER} +LIST=$l 2>&1 | head -c 20000000 > ${l/part/log}"; done | xargs -d '\n' -P ${J:-6} -I{} bash -c '{}'
python3 -I $here/report.py $W; rc=$?; echo "timing violations after reset: $(cat $W/log.gate.* | grep -c 'Timing violation')   logs $W"; exit $rc
