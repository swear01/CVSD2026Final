#!/bin/bash
# usage: [DEF="+define+DBG"] [RTL="a.v b.v"] [MAXC=300000] run_rtl.sh [PAT0 PAT1 ...]       (default: all six public patterns)
#   gate / post-layout: NETLIST=SCE_syn.v SDF=SCE_syn.sdf PERIOD=1.65 run_rtl.sh [PATn...]   (PERIOD patched into a scratch copy of 00_TB/testbench.sv, 1 ps resolution)
# Compiles v7/rtl/*.v + vendor SRAM model + the official 00_TB/testbench.sv (scratch copy: only MAX_CYCLE[, PERIOD, timescale] patched) with VCS, no FSDB,
# one compile+run per pattern in parallel in /var/tmp/v7/sim/<TAG>/ (TAG default rtl|gate). Prints PASS/FAIL + cycles per pattern; exit 0 only if all pass.
. "$(dirname "$(readlink -f "$0")")/common.sh"; setup_vcs
P=${*:-PAT0 PAT1 PAT2 PAT3 PAT4 PAT5}; T=${TAG:-$([ $GATEMODE = 1 ] && echo gate || echo rtl)}; W=$SCR/$T; rm -rf "$W"; mkdir -p "$W/tb" "$W/00_TB"
ln -s "$ROOT/00_TB/PATTERN" "$W/00_TB/PATTERN"
sed -e "s/^\`define MAX_CYCLE .*/\`define MAX_CYCLE ${MAXC:-300000}/" "$ROOT/00_TB/testbench.sv" > "$W/00_TB/testbench.sv"
if [ $GATEMODE = 1 ]; then sed -i -e "s/^\`define PERIOD .*/\`define PERIOD    $PERIOD/" -e 's#^`timescale .*#`timescale 1ns/1ps#' \
  -e "s#\`define SDF_FILE .*#\`define SDF_FILE \"$SDF\"#" "$W/00_TB/testbench.sv"; GD=GATE; else GD=; fi
for p in $P; do mkdir -p "$W/$p/work"; ( cd "$W/$p/work"
  [ $GATEMODE = 1 ] && X="$DUT -v $CBDK/Verilog/tsmc13_neg.v $SRAMV +define+GATE" || X="$DUT $SRAMV -v $CBDK/Verilog/tsmc13_neg.v"
  # official TB refers to ../00_TB/PATTERN relative to the cwd -> work/ is one level below $W/$p, so give each pattern its own 00_TB link
  ln -sfn "$W/00_TB" ../00_TB
  s=$SECONDS; vcs $(vcs_flags | grep -v SDFEN) +define+$p ${DEF:-} -Mdir=../csrc -o ../simv "$W/00_TB/testbench.sv" $X > ../build.log 2>&1 || { echo "$p BUILD-FAIL (see $W/$p/build.log)"; exit 0; }
  b=$((SECONDS-s)); timeout 3000 ../simv 2>&1 | head -c 300000000 > ../sim.log
  r=$(grep -h -E 'PASS!|FAIL!' ../sim.log | tr -s ' ' | head -1); c=$(grep -h 'Sim. Cycle' ../sim.log | sed 's/.*: //'); e=$(grep -m1 -h -E 'Runtime exceeded' ../sim.log)
  echo "$p ${r:-NO-RESULT} cycles=${c:--} ${e}(build ${b}s, sim $((SECONDS-s-b))s)" ) > "$W/$p/res.txt" & done; wait
cat "$W"/PAT*/res.txt | sort | sed 's/ \+/ /g'; echo "logs: $W/<PAT>/sim.log"
cat "$W"/PAT*/res.txt | grep -c PASS! | { read k; [ "$k" = "$(echo $P | wc -w)" ] && echo "ALL PASS ($k)" || { echo "NOT ALL PASS ($k/$(echo $P | wc -w))"; exit 1; }; }
