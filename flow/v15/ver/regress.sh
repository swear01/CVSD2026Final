#!/bin/bash
# regress.sh [quick|full] ["base rnd xprop inj rst porx porr latch official"]   the whole regression on v7/rtl (or RTL="files"); exit 0 only if everything passed.
#   env: J=26 jobs, SEED=n (default: time; printed), NEW=100 fresh fuzz images, KEEPGOING=1
#   DUTs: base = X-accurate RTL | rnd = all registers and memories start random (the real chip) | xprop = pessimistic X (predicts gate-level X hangs) | latch = +define+FARR_LATCH | inj = false violations and delayed replays (+INJ) | official = 00_TB/testbench.sv
#         rst = one-edge resets at chosen cycles of every FSM state, then a complete run | porx, porr = first run after power-on with a reset of 1, 2, 3 edges (one process per run; unknown / random start values)
#   checks per run: output words, cycle count sane, no extra word, protocol in reset, macro pins known, all 32 macros + frontier equal arch.cpp after every pass, queue/FIFO/read-after-write/row-spacing checks
here=$(cd "$(dirname "$(readlink -f "$0")")" && pwd); R=$(cd $here/../../.. && pwd); S=${SCRATCH:-/var/tmp/v7ver}; export SCRATCH=$S J=${J:-26}
lvl=${1:-full}; what=${2:-base rnd xprop inj rst porx porr latch official}; SEED=${SEED:-$(date +%s)}; T0=$SECONDS; TAG=${TAG:-$lvl.$(date +%m%d_%H%M%S).$$}; W=$S/run/$TAG; [ -e $W ] && { echo "$W exists"; exit 2; }; mkdir -p $W/new $W/rtl
[ -s $S/strip/s0_0.raw ] || python3 -I $here/craft2.py $S/strip
[ -s $S/corpus.list ] || { python3 -I $here/craft.py $S/raw; $here/corpus.sh; } || exit 1
# work on a copy: v7/rtl may be edited while the regression runs
for f in ${RTL:-$(python3 -I $here/rtlfiles.py $R/v7/rtl ${PREFER:-farray_ff.v})}; do cp $f $W/rtl/; done; export RTL="$(echo $W/rtl/*)"; ( cd $W/rtl; md5sum * ) > $W/rtl.md5
grep -q FARR_LATCH $RTL || what=${what/latch/}; echo "RTL $(cat $W/rtl/* | md5sum | cut -c1-8)  seed $SEED  level $lvl  logs $W"
for i in $(seq ${NEW:-$([ $lvl = quick ] && echo 0 || echo 100)}); do n=$((SEED*200+i)); $S/build/corpus/fuzz $((n%2000000000)) > $W/new/n$((n%2000000000)).raw & done; wait
python3 -I $here/mklist.py $S $R/00_TB/PATTERN $SEED $lvl $W || exit 1; bad=0
for m in $what; do ( case $m in latch) DEF=+define+FARR_LATCH $here/build.sh base;; inj|rst) $here/build.sh base;; porx) $here/build.sh xprop;; porr) $here/build.sh rnd;; official) :;; *) $here/build.sh $m;; esac ) > $W/dir.$m 2> $W/build.$m & done; wait; cat $W/build.* | sort -u
official() { p=$1; D=$W/off/$p/work; mkdir -p $D; cd $D; ln -sfn $R/00_TB ../00_TB; source /path/to/tools/vcs.sh cur >/dev/null 2>&1
  CB=$(ls -d /path/to/cell_library /path/to/cell_library 2>/dev/null | head -1)
  vcs -full64 -sverilog -q +notimingcheck +define+$p -o simv $R/00_TB/testbench.sv $RTL $R/sram_1024x8_t13/sram_1024x8_t13.v -v $CB/Verilog/tsmc13_neg.v > build.log 2>&1 || { echo "official $p BUILD FAIL"; return; }
  timeout 900 ./simv -no_save > sim.log 2>&1; echo "official $p $(grep -hoE 'PASS|FAIL' sim.log | head -1) cycles $(sed -n 's/Sim. Cycle: *//p' sim.log)"; }
export -f official; export R W; jobs=$W/jobs; : > $jobs
for m in $what; do [ $m = official ] && { for p in PAT0 PAT1 PAT2 PAT3 PAT4 PAT5; do echo "official $p > $W/res.official.$p" >> $jobs; done; continue; }
  D=$(cat $W/dir.$m); [ -x "$D/simv" ] || { echo "$m: not built"; bad=1; continue; }
  case $m in rst) split -l 24 -a 3 $W/list.$m $W/part.$m.;; por?) split -l 1 -a 3 $W/list.$m $W/part.$m.;; *) split -n r/$(( ($(wc -l < $W/list.$m) + 11) / 12 )) -a 3 $W/list.$m $W/part.$m.;; esac
  for l in $W/part.$m.*; do echo "cd $W; timeout 6000 $D/simv -no_save +vcs+initreg+$RANDOM $([ $m = inj ] && echo +INJ +MAXC=600000 +ntb_random_seed=$RANDOM) +LIST=$l 2>&1 | grep -av "^SEAM " | head -c 40000000 > ${l/part/log}" >> $jobs; done; done
xargs -a $jobs -d '\n' -P $J -I{} bash -c '{}'
python3 -I $here/report.py $W || bad=1
echo "wall $((SECONDS-T0))s"; [ $bad = 0 ] && echo "REGRESSION PASS" || echo "REGRESSION FAIL"; exit $bad
