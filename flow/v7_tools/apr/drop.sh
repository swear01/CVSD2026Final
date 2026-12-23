#!/bin/bash
# drop.sh <commit | rtl dir | SCE.v> <name>   RTL commit -> RTL sims + reset check -> DC (each PERS) -> gate PAT0 -> APR (first PERS) -> sign-off. Run it as one background job.
#   env: PERS("2.00 1.90") UNCS("0.1 0.1": compile uncertainty per run; CYCLE 2.30 with 0.50 compiles like 1.90 with 0.10; "0.40i0.35" adds ICGE=0.35, clock-gate enables 0.35 tighter)  P(1.6)  ROWS(r70,70)  TAFORM(0; 1 = submission syn.tcl) BLKGRP NSRAM(32) MACMAP EARLY DTGT ...(passed to run_apr.sh)  PATS("0 2 5")  GP(3.3 gate-sim period: ICG delay is not in the DC slack)  HOST(host2)  UPTO=syn stops before APR
#   Tags: syn/<name>_<period>u<unc>, apr/<name>. A failed RTL sim or reset check stops everything before APR.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd); V=$(cd "$here/.." && pwd); cd $V/..; src=$1; if [ -e "$src" ]; then src=$(readlink -f "$src"); c=$src; else c=$(git rev-parse --short "$src") || exit 2; fi; n=$2; HOST=${HOST:-host2}; S=/var/tmp/v7; PERS=${PERS:-2.00 1.90}; P=${P:-1.6}
r() { ssh -o BatchMode=yes $HOST "$1" 2> >(grep -v locale >&2); }
d=$S/be/drop_$n; [ -e $d ] && { echo "$d exists"; exit 3; }; mkdir -p $d/src $d/mon
x=""; if [ -f "$src" ]; then cp "$src" $d/src/SCE.v
elif [ -d "$src" ]; then for f in top dp farr meet bt; do cat "$src/$f.v" >> $d/src/SCE.v || exit 2; done
  for f in "$src"/*.v; do case $(basename $f) in top.v|dp.v|farr.v|meet.v|bt.v) ;; *) x="$x $f";; esac; done   # extra files are reported, not added
else for f in top dp farr meet bt; do git show $c:v7/rtl/$f.v >> $d/src/SCE.v || exit 2; done
x=$(git ls-tree --name-only $c v7/rtl/ | grep '\.v$' | grep -vE '/(top|dp|farr|meet|bt)\.v$'); for f in $x; do git show $c:$f >> $d/src/SCE.v; done; fi
cat $d/src/SCE.v - > $d/mon/SCE.v <<'M'
module rstmon; integer n=0; always @(posedge testbench.clk) if (testbench.rst===1'b1) begin n=n+1; $display("RSTMON edge %0d rdy %b valid %b",n,testbench.u_SCE.o_in_ready,testbench.u_SCE.o_out_valid); end endmodule
M
echo "DROP $n commit $c extra files: ${x:-none} sha $(sha256sum < $d/src/SCE.v | cut -c1-12) $(date +%T)"; grep -nE 'rst *(<=|=) *i_rst' $d/src/SCE.v
r "mkdir -p $S/be"; rsync -a $d $HOST:$S/be/
U=(${UNCS:-}); i=0; for p in $PERS; do u=${U[$i]:-0.1}; i=$((i+1)); HOST=$HOST MAXCORES=${MAXCORES:-3} NSRAM=${NSRAM:-32} RETIME=0 UNC=${u%%i*} ICGE=$([[ $u == *i* ]] && echo ${u#*i}) TAFORM=${TAFORM:-0} bash $V/syn/run_syn.sh $d/src/SCE.v $p ${n}_${p}u$u ||  exit 4; done
r "cd $PWD; SIMJ=${SIMJ:-3} bash v7/apr/sim.sh rtl $S/be/drop_$n/mon 3.0 10ps $S/be/drop_$n/rtl 0 1 2 3 4 5; grep -hE 'RSTMON edge [23] ' $S/be/drop_$n/rtl/01_RTL/p0/sim.log | head -2" | tee $d/rtl.txt
[ $(grep -c 'PASS!' $d/rtl.txt) = 6 ] && grep -q 'edge 2 rdy 0 valid 0' $d/rtl.txt || { echo "DROP $n STOP: RTL sim or reset check failed"; exit 5; }
i=0; P0=$PERS; PERS=""; for p in $P0; do PERS="$PERS ${p}u${U[$i]:-0.1}"; i=$((i+1)); done; PERS=${PERS# }; p1=${PERS%% *}
for p in $PERS; do r "until [ -s $S/syn/${n}_$p/02_SYN/summary.txt ]; do sleep 5; done; cd $S/syn/${n}_$p/02_SYN; echo == ${n}_$p \$(cat DONE); grep -hE 'Total Negative Slack|std-cell area|-- max|-- min' summary.txt; python3 -I $V/syn/groups.py Report/ends.rpt 8"
  r "cd $S/syn/${n}_$p/02_SYN; m=\$(grep -cE '^ *sram_1024x8_t13 ' Netlist/SCE_syn.v); s=\$(awk '/slack/{print \$NF; exit}' Report/SCE_syn.timing_max); echo \"CHECK ${n}_$p macros \$m (want ${NSRAM:-32}) setup slack \$s (submission needs >= 0 at this CYCLE)\"; [ \$m = ${NSRAM:-32} ]" || { echo "DROP $n STOP: macro count"; exit 6; }
  if [ $p = $p1 ]; then r "test -s $S/syn/${n}_$p/02_SYN/Netlist/SCE_syn.v" || { echo "DROP $n STOP: no netlist"; exit 6; }
    [ "${UPTO:-}" = syn ] || { HOST=$HOST bash $here/run_apr.sh $HOST:$S/syn/${n}_$p/02_SYN/Netlist/SCE_syn.v $P ${ROWS:-r70,70} $n || exit 7; }; fi; done
r "cd $PWD; SIMJ=1 bash v7/apr/sim.sh gate $S/syn/${n}_$p1/02_SYN/Netlist ${GP:-3.3} 10ps $S/be/drop_$n/gate 0"
[ "${UPTO:-}" = syn ] && exit 0
r "until [ -s $S/apr/$n/RC ]; do sleep 10; done; cd $PWD; cat $S/apr/$n/TIMES; grep -hE '^V7 (G|DIE|DUTY (start|end)|DRC|LOOP|SIGN|DONE)' $S/apr/$n/apr.out | cut -c1-230; python3 -I v7/apr/area.py $S/apr/$n/netlist.v $S/apr/$n/out/st_pr.v; SIMJ=3 NSRAM=${NSRAM:-32} bash v7/apr/run_sign.sh $n ${PATS:-0 2 5}"
