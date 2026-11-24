#!/bin/bash
# usage: [RTL=variant.v] [RH=host] tools/fsim.sh [PAT0 PAT1 ...]   RTL sim of final/01_RTL on a lab server with VCS (never iverilog).
# Copies final/ to $RH:cvsd_final/<tag>, runs each pattern in parallel without FSDB; env RH (default host3), DEF (extra +define).
set -e
RH=${RH:-host3}; F=$(cd "$(dirname "$0")/.." && pwd); TAG=${TAG:-w$$}
ssh -o BatchMode=yes $RH "mkdir -p cvsd_final/$TAG"; rsync -a --delete --exclude '*.fsdb' --exclude 'materials' "$F/" $RH:cvsd_final/$TAG/
[ -n "${RTL:-}" ] && rsync -a "$RTL" $RH:cvsd_final/$TAG/01_RTL/SCE.v
ssh -o BatchMode=yes $RH "cd cvsd_final/$TAG/01_RTL && source /path/to/tools/vcs.sh cur >/dev/null 2>&1 &&
  sed -e 's#/path/to/cell_library#/path/to/cell_library#' -e '/FSDB/d' -e '/fsdbon/d' rtl_sim.f > fsim.f &&
  for P in ${*:-PAT0 PAT1 PAT2 PAT3 PAT4 PAT5}; do
    ( timeout 1800 vcs -full64 -R -q -f fsim.f +define+\$P $DEF -Mdir=csrc_\$P -o simv_\$P > sim_\$P.log 2>&1;
      echo \"\$P \$(grep -h -E 'PASS!|FAIL!' sim_\$P.log | tr -s ' ') \$(grep -h 'Sim. Cycle' sim_\$P.log) \$(grep -m1 -h -E 'Error|Mismatched' sim_\$P.log)\" ) &
  done; wait"
