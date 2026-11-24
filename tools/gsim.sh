#!/bin/bash
# usage: TAG=<syn tag already on $RH> PERIOD=2.4 final/tools/gsim.sh [PAT2 PAT5]   gate sim (VCS + SDF + SRAM models) of the netlist left by syn.sh
# Works on a scratch copy cvsd_final/g_$TAG on $RH (testbench PERIOD patched there, repo 00_TB untouched).
set -e
RH=${RH:-host3}; TAG=${TAG:?set TAG}; PERIOD=${PERIOD:?set PERIOD}
ssh -o BatchMode=yes $RH "G=cvsd_final/g_$TAG; rm -rf \$G; cp -r cvsd_final/$TAG \$G; cd \$G &&
  sed -i 's/^\`define PERIOD .*/\`define PERIOD    $PERIOD/' 00_TB/testbench.sv &&
  cp 02_SYN/Netlist/SCE_syn.v 02_SYN/Netlist/SCE_syn.sdf 03_GATE/ && cd 03_GATE &&
  sed -i -e '/fsdbon/d' -e 's#^// \(../sram_1024x8_t13/sram_1024x8_t13.v\)#\1#' -e 's#/path/to/cell_library#/path/to/cell_library#' gate_sim.f &&
  source /path/to/tools/vcs.sh cur >/dev/null 2>&1 &&
  for P in ${*:-PAT2 PAT5}; do
    ( timeout 7200 vcs -full64 -R -q -f gate_sim.f -debug_access+all +define+\$P -Mdir=csrc_\$P -o simv_\$P > gate_\$P.log 2>&1;
      echo \"\$P \$(grep -h -E 'PASS!|FAIL!|Error' gate_\$P.log | head -2 | tr -s ' ') \$(grep -h -E 'Sim. Cycle|Total Time' gate_\$P.log | tr -s ' ' | tr '\n' ' ') tviol \$(grep -c 'Timing violation' gate_\$P.log)\" ) &
  done; wait"
