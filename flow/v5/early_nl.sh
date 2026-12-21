#!/bin/bash
# early_nl.sh DIR TAG PERIOD post|gate ["RC list"] : SDF sims of PAT0 with the first word offered early (VD = 0/1/2 cycles after release, h = high during reset)
S=$1; tag=$2; T=$3; st=$4; RCS=${5:-"2 3 5"}; TA=$HOME/.local/state/sce356/ta3/1151_final; W=/var/tmp/v5/earlynl/${tag}_$st; rm -rf $W
if [ $st = post ]; then d=05_POST; f=post_sim.f; n=SCE_pr; else d=03_GATE; f=gate_sim.f; n=SCE_syn; fi; mkdir -p $W/$d; cd $W
ln -s $TA/sram_1024x8_t13 .; cp -r $TA/00_TB .
T=$T python3 -I - <<'P'
import re,os
p='00_TB/testbench.sv'; s=open(p).read(); s=re.sub(r'(?m)^`define PERIOD .*','`define PERIOD '+os.environ['T'],s); s=re.sub(r'(?m)^`define RST_CYCLE .*','`define RST_CYCLE `RC',s); s=s.replace('2_500_000','80_000').replace('1ns/10ps','1ns/1ps')
a="    wait (rst === 1'b1);\n    wait (rst === 1'b0);\n    \n    @(posedge clk);\n    @(posedge clk);\n\n    #(`I_DELAY);\n"
assert s.count(a)==1
b="    wait (rst === 1'b1);\n`ifndef VH\n    wait (rst === 1'b0);\n    if (`VD > 0) begin repeat (`VD) @(posedge clk); #(`I_DELAY); end\n`endif\n"
open(p,'w').write(s.replace(a,b))
P
cp $S/$n.{v,sdf} $d/; cp /var/tmp/v5/rstmon.sv $d/; cd $d
sed -e 's#/path/to/cell_library#/path/to/cell_library#' -e 's#^// \.\./sram_1024x8_t13/sram_1024x8_t13.v#../sram_1024x8_t13/sram_1024x8_t13.v#' $TA/$d/$f > f; printf '\n./rstmon.sv\n' >> f
source /path/to/tools/vcs.sh cur >/dev/null 2>&1
for rc in $RCS; do for vd in 0 1 2 h; do ( m=r${rc}v$vd; mkdir $m; x="+define+VD=$vd"; [ $vd = h ] && x="+define+VD=0+VH"
 nice -n 9 vcs -full64 -q -debug_access -f f +define+PAT0 +define+RC=$rc $x -top testbench -top rstmon2 -Mdir=$m/csrc -o $m/simv > $m/comp.log 2>&1; nice -n 9 timeout 1500 ./$m/simv > $m/sim.log 2>&1
 echo "$st T=$T RST=$rc valid=$vd $(grep -E 'PASS!|FAIL!|Sim. Cycle|exceed' $m/sim.log | tr -s ' \n' ' ') tchk=$(grep -c 'Timing violation' $m/sim.log) sdferr=$(grep -c -i 'SDF.*error' $m/comp.log)" ) & done; done; wait
