#!/bin/bash
# unpack_sim.sh ARCHIVE WORKDIR [JOBS=2] : unpacks the ADFP archive into an empty directory, adds only the TA testbench, patterns and SRAM model, and runs all 18 simulations with the file lists of the archive.
# Periods come from reports/design.spec in the archive. Local changes: library path, no FSDB dump.
set -euo pipefail
a=$(readlink -f "$1"); [ ! -e "$2" ] || { echo "$2 exists"; exit 1; }; mkdir -p "$2"; cd "$2"; J=${3:-2}; TA=$HOME/.local/state/sce356/ta3/1151_final; L=/path/to/cell_library
tar tzf "$a" | grep -vE '^team055_final(/|$)' && { echo "path outside team055_final"; exit 1; }; tar xzf "$a"; cd team055_final; [ -z "$(find . -type l)" ] || { echo links; exit 1; }
cp -r $TA/00_TB $TA/sram_1024x8_t13 .; sha256sum 01_RTL/SCE.v 0[35]*/SCE* 04_APR/SCE.gds; ulimit -c 0
set +u; source /path/to/tools/vcs.sh cur >/dev/null 2>&1; set -u
one() { d=$1 f=$2 T=$3 p=$4; w=run_$p; mkdir -p ../$d.$p; cp -r $d 00_TB ../$d.$p/; ln -s $PWD/sram_1024x8_t13 ../$d.$p/; cd ../$d.$p; sed -i -E "s/^(\`define PERIOD +)[0-9.]+/\1$T/" 00_TB/testbench.sv; cd $d
  sed -i -e "s#/path/to/cell_library#$L#" -e '/^+fsdbon/d; /define+FSDB/d; /\/usr\/cad\//d' $f; vcs -R -full64 +vcs+lic+wait -f $f +define+PAT$p > log 2>&1 || true
  echo "$d T=$T PAT$p $(grep -ohE 'PAT[0-9] PASS!|FAIL!|Sim. Cycle: [0-9]+' log | tr '\n' ' ') tchk $(grep -c 'Timing violation' log || true) sdferr $(grep -ciE 'Error-\[SDF|SDFCOM_.*Error|SDF.*not found' log || true) err $(grep -c '^Error' log || true) sdf $(grep -c 'Doing SDF annotation' log || true)"; }
export -f one; export L
P() { grep "^$1-SIM clock" reports/design.spec | grep -oE '[0-9.]+$'; }
for p in 0 1 2 3 4 5; do echo "01_RTL rtl_sim.f $(P RTL) $p"; echo "03_GATE gate_sim.f $(P GATE) $p"; echo "05_POST post_sim.f $(P POST) $p"; done | sort | xargs -P $J -L1 bash -c 'one $0 $1 $2 $3' | sort | tee ../RESULT.txt
echo "passed $(grep -cE 'PASS! .*tchk 0 sdferr 0 err 0' ../RESULT.txt) of 18"
