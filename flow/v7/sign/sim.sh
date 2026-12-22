#!/bin/bash
# sim.sh <rtl|gate|post> <dir with SCE.v | SCE_syn.v+.sdf | SCE_pr.v+.sdf> <period> <1ps|10ps> <outdir> <PAT...>
# TA testbench v3 (28435f2a), only PERIOD (and the timescale for 1ps) changed; no waveform. One line per pattern, parallel (SIMJ, default 6).
set -eo pipefail
CELLV=${CELLV:-/path/to/cell_library/Verilog/tsmc13_neg.v}  # CELLV = diagnostic model override, never for sign-off
k=$1; src=$(readlink -f "$2"); T=$3; u=$4; o=$5; shift 5; TA=$HOME/.local/state/sce356/ta3/1151_final; L=/path/to/cell_library
case $k in rtl) d=01_RTL f="+notimingcheck ./SCE.v" ;; gate) d=03_GATE f="./SCE_syn.v -v $CELLV +define+GATE";; post) d=05_POST f="./SCE_pr.v -v $CELLV +define+POST";; *) exit 2;; esac
mkdir -p "$o/00_TB" "$o/$d"; o=$(readlink -f "$o"); cp "$src"/SCE* "$o/$d/"; ln -sfn $TA/00_TB/PATTERN "$o/00_TB/PATTERN"; ln -sfn $TA/sram_1024x8_t13 "$o/sram_1024x8_t13"
echo "28435f2a53de15d09fa99175a0af2c3cc33cbb9d61734de84c5f82988995ac5d  $TA/00_TB/testbench.sv" | sha256sum -c --quiet -
sed -E "s/^(\`define PERIOD +)[0-9.]+/\1$T/" $TA/00_TB/testbench.sv > "$o/00_TB/testbench.sv"; [ $u = 1ps ] && sed -i 's#^`timescale 1ns/10ps#`timescale 1ns/1ps#' "$o/00_TB/testbench.sv"
grep -q "define PERIOD .*$T" "$o/00_TB/testbench.sv"; cd "$o/$d"; source /path/to/tools/vcs.sh cur >/dev/null 2>&1; ulimit -c 0
[ $k = rtl ] || f="$f -diag=sdf:verbose +maxdelays -negdelay +neg_tchk"
one() { p=$1; mkdir -p p$p; vcs -full64 +vcs+lic+wait -q +v2k -sverilog ../00_TB/testbench.sv $f ../sram_1024x8_t13/sram_1024x8_t13.v +define+PAT$p -Mdir=p$p/csrc -o p$p/simv > p$p/comp.log 2>&1 || true
 timeout 7200 ./p$p/simv +vcs+lic+wait 2>&1 | head -c 200000000 > p$p/sim.log || true
 echo "$k T=$T $u PAT$p $(grep -hE 'PASS!|FAIL!|Sim. Cycle|exceeded' p$p/sim.log | tr -s ' \n' ' ') tchk $(grep -c 'Timing violation' p$p/sim.log) sdferr $(grep -ciE 'Error-\[SDF|SDF Error|SDFCOM_CNOF|SDFCOM_.*Error|SDF.*not found' p$p/comp.log) err $(grep -c '^Error' p$p/comp.log)"; rm -rf p$p/csrc p$p/simv.daidir; }
export -f one; export k T u f; printf '%s\n' "$@" | xargs -P ${SIMJ:-6} -I{} bash -c 'one {}' | sort
