#!/bin/bash
# rstmon.sh UNPACKDIR : reset and SRAM-input monitor, PAT0, on the three simulation directories left by unpack_sim.sh
set -u; h=$(cd "$(dirname "$0")" && pwd); cd "$1"; set +u; source /path/to/tools/vcs.sh cur >/dev/null 2>&1; set -u; ulimit -c 0
for k in 01_RTL 03_GATE 05_POST; do o=mon_$k; [ ! -e $o ] || exit 1; mkdir $o; cp -r $k.0/00_TB $k.0/$k $o/; cp -P $k.0/sram_1024x8_t13 $o/; cp $h/rstmon.sv $o/$k/
 ( cd $o/$k; rm -rf simv* csrc; f=$(ls *_sim.f); printf '\n./rstmon.sv\n' >> $f; vcs -full64 +vcs+lic+wait -q -debug_access -f $f +define+PAT0 -top testbench -top rstmon2 -o simv > comp.log 2>&1; ./simv > sim.log 2>&1
 echo "== $k $(grep -c ^Error comp.log)"; grep -E '^RM|PASS!|FAIL!' sim.log; grep '^SM ' sim.log | head -5; grep SMSUM sim.log | awk '{split($4,a,"=");split($5,b,"=");w+=a[2];s+=b[2];n++} END{print "SRAMs",n,"wenx",w,"addrx",s}'; echo "tchk $(grep -c 'Timing violation' sim.log)" )
done
