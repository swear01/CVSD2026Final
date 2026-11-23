#!/bin/bash
# aprbatch.sh SW SDC "TAG:CH:GAP" ... : launch every variant on host6 at once (sweep SW, SDC dir), chain each into
# apr2post.sh, then print one table. Floorplans that fail the FP gate stop at minute 2. Run from the Mac.
set -u
SW=$1; SDC=$2; shift 2
L=${LOGDIR:-/tmp}/aprbatch_$$; mkdir -p $L
for v in "$@"; do
  IFS=: read T CH GAP TS <<< "$v"
  timeout 60 ssh host6 "cd ~/cvsd_final_apr/b9 && RSP=1.0 ROF=1.0 GAP=$GAP TS=${TS:-0.02} SDC=$SDC SW=$SW bash launch6.sh $T in $CH 6.5 0" 2>/dev/null
  (timeout 9000 bash $(dirname $0)/apr2post.sh $T out 2>&1 | grep -v 'too many' > $L/$T.txt) &
done
wait
for v in "$@"; do T=${v%%:*}; echo "== $T $(tr '\n' ' ' < $L/$T.txt)"; done
