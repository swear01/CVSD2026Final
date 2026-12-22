# tar_accept.sh TAR TAG : unpack the ADFP tar and run the untouched TA v3 testbench in 01_RTL (10), 03_GATE (2.60), 05_POST (1.600), PAT0-5
T=$HOME/.local/state/sce356/ta3/1151_final; W=/var/tmp/v4/acc_$2; rm -rf $W; mkdir -p $W; tar xzf $1 -C $W; source /path/to/tools/vcs.sh cur >/dev/null 2>&1
C="s#/path/to/cell_library#/path/to/cell_library#"
for sg in 01_RTL:rtl_sim.f:10.0 03_GATE:gate_sim.f:2.60 05_POST:post_sim.f:1.600; do IFS=: read d f per <<< "$sg"; R=$W/run_$d; mkdir -p $R/00_TB $R/$d; ln -s $T/sram_1024x8_t13 $R/; ln -s $T/00_TB/PATTERN $R/00_TB/
 sed "s/^\`define PERIOD .*/\`define PERIOD $per/" $T/00_TB/testbench.sv > $R/00_TB/testbench.sv; cp $W/team055_final/$d/SCE* $R/$d/ ; sed "$C" $W/team055_final/$d/$f > $R/$d/f; diff $W/team055_final/$d/$f $T/$d/$f > $R/f.diff
 for p in 0 1 2 3 4 5; do ( cd $R/$d; mkdir p$p; nice vcs -full64 -q -f f +define+PAT$p -Mdir=p$p/csrc -o p$p/simv > p$p/comp.log 2>&1; timeout 3000 ./p$p/simv > p$p/sim.log 2>&1; echo "$d T=$per PAT$p $(grep -E "PASS!|FAIL!|Sim. Cycle|exceeded" p$p/sim.log | tr -s " \n" " ") tchk $(grep -c "Timing violation" p$p/sim.log)" ) & done; done; wait
