#!/bin/bash
# xgate.sh <netlist.v> <sdf> <period ns> <synthesis netlist the layout started from> [images]
# X gate for any gate netlist of SCE (synthesis, ctsopt, route, final). Run on host1; J=4 jobs. PASS only if every run passes.
#   stress: bt's retry registers forced to X until the first burst returns (netlists with bseen_reg: they must be known on their own instead)
#   plain : the same design without forcing, incl. b0_30 and PAT0, on which bk4 and d hung
# LIST=short_ runs 7 images only (control). The testbench drives reset and inputs 1 ns after the edge, like TA testbench v3 (fixed 05:35; results before that on layout netlists are void).
# Every register bit of the synthesis netlist must be found by name; else MISSING and exit 3. SDF must annotate all IOPATHs.
H=$(cd "$(dirname "$(readlink -f "$0")")" && pwd); NETLIST=$(readlink -f "$1"); SDF=$(readlink -f "$2"); PERIOD=$3; REF=$(readlink -f "$4")
[ -s "$NETLIST" ] && [ -s "$SDF" ] && [ -s "$REF" ] && [ -n "$PERIOD" ] || { echo "usage: xgate.sh netlist sdf period synthesis_netlist"; exit 2; }
export SCRATCH=${SCRATCH:-/var/tmp/v7xg}; . "$H/../common.sh"; setup_vcs; build_gold
W=$SCRATCH/xg_$({ echo $PERIOD; cat "$NETLIST" "$SDF" "$H/mk.py"; } | md5sum | cut -c1-10)_$$; mkdir -p "$W/r"; cd "$W" || exit 2; T0=$SECONDS
A=$(python3 -I "$H/mk.py" "$REF" x -list) || exit 3; echo "synthesis: $A"; A=$(sed 's/.*absent //; s/ /,/g' <<< "$A")
python3 -I "$H/mk.py" "$NETLIST" xg.v "$A" | tee mk.log; [ ${PIPESTATUS[0]} = 0 ] || { echo "XGATE FAIL (registers not found) $NETLIST"; exit 3; }
grep -q 'bseen yes' mk.log && M=2 || M=1
echo "\`define SDF_FILE \"$SDF\"" > sdf.vh
nice -n 15 vcs $(vcs_flags) +incdir+$PWD -debug_access+all -Mdir=csrc -o simv -top testbench -top xgate "$TBD/tb_img.sv" xg.v "$NETLIST" $SRAMV -v $CBDK/Verilog/tsmc13_neg.v > build.log 2>&1 || { echo "XGATE FAIL (build) $W/build.log"; exit 3; }
one() { b=$(basename "$1" .raw)_s$2_m$3; d=r/$b; mkdir -p $d; "$BIN/gold" "$1" $2 $d/in.dat $d/gold.dat || exit 1
  ( cd $d; timeout 1500 nice -n 15 ../../simv -no_save +XG=$3 +IN=in.dat +GOLD=gold.dat +SEAM=$2 +PERIOD=$PERIOD +MAXC=${4:-60000} 2>&1 | head -c 50000000 > sim.log )
  echo "$b $(grep -hE '^RESULT|XGATE (forced|REG|first)' $d/sim.log | sed 's/  */ /g' | tr '\n' ' ') viol=$(grep -c 'iolation' $d/sim.log)"; }
export -f one; export BIN PERIOD
{ sed "s#\$# 3 $M 60000#" "$H/${LIST:-}stress.txt"; sed 's/ 3$/ 3 0 60000/; s/ 32$/ 32 0 130000/' "$H/${LIST:-}plain.txt"; } | sed "s#^#$H/#" > jobs.txt
nice -n 15 xargs -a jobs.txt -P ${J:-4} -L1 bash -c 'one "$@"' _ > res.txt
n=$(wc -l < jobs.txt); ok=$(grep 'RESULT PASS' res.txt | grep -v 'REGISTER X' | grep 'viol=0$' | grep -cE '_m0 |_m2 .*first burst|_m1 .*forced.*first burst'); grep -vE 'RESULT PASS.*viol=0$' res.txt; grep 'REGISTER X' res.txt
iop=$(find . -name sdfAnnotateInfo | head -1 | xargs grep -m1 'No. of Pathdelays' | grep -c '= 100.00%')
[ $ok = $n ] && [ "$iop" = 1 ] && r=PASS || r=FAIL; echo "XGATE $r $ok/$n ${LIST:+SHORT LIST, not a sign-off }tb=$(md5sum < "$TBD/tb_img.sv" | cut -c1-8) mode=$M period=$PERIOD IOPATH100=$iop $((SECONDS-T0))s $NETLIST  dir $W"; [ $r = PASS ]
