# fmrtl.sh TAG RTL IMPL SVF : Formality RTL vs netlist, detached; result in /var/tmp/v5/lec/rtl_TAG
W=/var/tmp/v5/lec/rtl_$1; rm -rf $W; mkdir -p $W; cd $W; cp $2 SCE.v; cp $3 impl.v; cp $4 default.svf; cp ../fmrtl.tcl fm.tcl
cp /path/to/cell_library/SynopsysDC/db/slow.db ~/cvsd_final_apr/b2/sram_1024x8_t13/sram_1024x8_t13_slow_syn.db .; cp ~/.agent-worktrees/cvsd-final-sce-main/exp/v232/e3sign/lec/inner.sh .
sha256sum SCE.v impl.v default.svf > inputs.sha256; unset DISPLAY
export EDA_CONTAINER_IMAGE=eda-container; setsid nohup /path/to/tools/docker-shell bash /work/inner.sh > docker.log 2>&1 </dev/null &
