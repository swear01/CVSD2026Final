#!/bin/bash
# O1 FINAL v23.1: TA-testbench sims from tar files. usage: tasim.sh <rtl|gate|post> <period> <PAT list...>
# Working copies only: TB PERIOD set per design.spec; filelists: /path/to/share lib root -> /apps, +fsdbon/+define+FSDB dropped (no waveform dump).
set -eo pipefail
kind=$1; per=$2; shift 2
R=/var/tmp/o1final.qLqL; X=$R/extract/team055_final; TA=$HOME/.local/state/sce356/ta3/1151_final
W=$R/tasim/$kind; rm -rf $W; mkdir -p $W/00_TB; cd $W
echo "28435f2a53de15d09fa99175a0af2c3cc33cbb9d61734de84c5f82988995ac5d  $TA/00_TB/testbench.sv" | sha256sum -c -
sed -E 's/^(`define PERIOD +)10\.0/\1'"$per"'/' $TA/00_TB/testbench.sv > 00_TB/testbench.sv
diff $TA/00_TB/testbench.sv 00_TB/testbench.sv || true
ln -s $TA/00_TB/PATTERN 00_TB/PATTERN; ln -s $TA/sram_1024x8_t13 .
case $kind in rtl) d=01_RTL f=rtl_sim.f;; gate) d=03_GATE f=gate_sim.f;; post) d=05_POST f=post_sim.f;; esac
cp -r $X/$d .; cd $d
sed -i -e 's#/path/to/cell_library#/path/to/cell_library#' -e '/^+fsdbon/d' -e '/^+define+FSDB/d' $f
diff $X/$d/$f $f || true
source /path/to/tools/vcs.sh cur >/dev/null 2>&1; ulimit -c 0
for P in "$@"; do
 ( nice -n 9 timeout -k 300 7200 vcs -R -full64 -f $f +define+PAT$P -Mdir=csrc_$P -o simv_$P > ${kind}_sim_PAT$P.log 2>&1
   echo "$kind PAT$P per $per: $(grep -hE 'PASS!|FAIL!|Runtime exceeded' ${kind}_sim_PAT$P.log | tr -s ' ' | head -1) $(grep -hE 'Sim. Cycle|Total Time' ${kind}_sim_PAT$P.log | tr -s ' ' | tr '\n' ' ') tchk $(grep -c 'Timing violation' ${kind}_sim_PAT$P.log) sdf_err $(grep -ciE 'Error-\[SDF|SDFCOM_.*Error' ${kind}_sim_PAT$P.log)" ) &
done; wait
