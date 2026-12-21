# stack.sh SRCHOST:DBDIR TAG : guide STA @1.600 (SI+A76) of an ECO checkpoint -> /var/tmp/v4/sta/TAG/{paths.rpt,ends.tsv,guide}
g=/var/tmp/v4/sta/$2; rm -rf $g; mkdir -p $g/DBS $g/out $g/tmp; cd $g; R=~/.agent-worktrees/cvsd-final-sce-main/exp/o2/rows
rsync -aL $1/ DBS/src.dat/ ; cp $R/a76.tcl .; cp $R/sta.tcl .; ln -sfn $HOME/cvsd_final_apr/b2/library library; ln -sfn $HOME/cvsd_final_apr/b2/sram_1024x8_t13 sram_1024x8_t13
source $HOME/cvsd_final_apr/invenv.sh >/dev/null 2>&1; export TMPDIR=$g/tmp
timeout -k 300 1500 innovus -no_gui -overwrite -files sta.tcl -log sta > sta.out 2>&1 </dev/null; grep -E "^E O3|SKERR" sta.out
