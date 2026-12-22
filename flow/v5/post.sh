#!/bin/bash
# post.sh <dir with SCE_pr.{v,sdf}> <tag> <period> [pats] [timescale 1ps|10ps]: TA-TB post-layout SDF sims with reset/SRAM monitors
S=$1; tag=$2; T=$3; P=${4:-"0 1 2 3 4 5"}; ts=${5:-1ps}; TA=$HOME/.local/state/sce356/ta3/1151_final; W=/var/tmp/v5/post/${tag}_${T}_$ts; rm -rf $W; mkdir -p $W/05_POST $W/00_TB; cd $W
ln -s $TA/sram_1024x8_t13 .; ln -s $TA/00_TB/PATTERN 00_TB/; sed "s/^\`define PERIOD .*/\`define PERIOD $T/;s#1ns/10ps#1ns/$ts#" $TA/00_TB/testbench.sv > 00_TB/testbench.sv; diff $TA/00_TB/testbench.sv 00_TB/testbench.sv > tb.diff
cp $S/SCE_pr.{v,sdf} 05_POST/; cp /var/tmp/v5/rstmon.sv 05_POST/; cd 05_POST
sed -e 's#/path/to/cell_library#/path/to/cell_library#' -e 's#^// \.\./sram_1024x8_t13/sram_1024x8_t13.v#../sram_1024x8_t13/sram_1024x8_t13.v#' $TA/05_POST/post_sim.f > f; printf '\n./rstmon.sv\n' >> f
source /path/to/tools/vcs.sh cur >/dev/null 2>&1
for p in $P; do ( mkdir p$p; nice -n 9 vcs -full64 -q -f f +define+PAT$p -top testbench -top rstmon2 -Mdir=p$p/csrc -o p$p/simv > p$p/comp.log 2>&1; nice -n 9 timeout 3000 ./p$p/simv > p$p/sim.log 2>&1
 echo "$tag T=$T $ts PAT$p $(grep -E 'PASS!|FAIL!|Sim. Cycle|exceeded' p$p/sim.log | tr -s ' \n' ' ') tchk $(grep -c 'Timing violation' p$p/sim.log) lateSM $(grep '^SM ' p$p/sim.log | grep -vc 'c=[123] ') | $(grep '^RM edge=[45678] ' p$p/sim.log | sed 's/.*rst=/r/;s/in_ready=//;s/out_valid=//' | tr '\n' ',')" ) & done; wait
