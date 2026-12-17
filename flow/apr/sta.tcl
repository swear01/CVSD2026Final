# O3 e8690 guide STA @1.600, SI on + A76, unc 0 (G2-style), av_max setup. Guide only.
source /home/user/.agent-worktrees/cvsd-final-sce-main/exp/o2/w160/sion/lib.tcl
restoreDesign DBS/src.dat SCE
setMultiCpuUsage -localCpu 4
setAnalysisMode -analysisType onChipVariation -cppr both
setExtractRCMode -engine postRoute -coupled true
setDelayCalMode -SIAware true
setSIMode -setup_slack 3.0 -hold_slack 3.0
foreach group {r2o reg2reg ICGE SRAMQ_L WINB} { catch {setPathGroupOptions $group -slackAdjustment 0} }
update_constraint_mode -name func_mode -sdc_files [list $::env(HOME)/.local/state/r1540x/w4-exec/T3_1.560.sdc]
extractRC
set ::dsr [dbGet [dbGet -p2 top.insts.cell.name sram_1024x8_t13].name]
g2per 1.600
puts "O3 SI [getDelayCalMode -SIAware -quiet] A76 [getSIMode -setup_slack -quiet]/[getSIMode -hold_slack -quiet]"
line O3_E8690_1600
set ps [report_timing -late -max_paths 100000 -nworst 1 -unique_pins -max_slack 0.005 -collection]
set fh [open out/ends.tsv w]
foreach_in_collection p $ps { puts $fh [format "%.4f\t%s\t%s" [get_property $p slack] [gp $p launching_point] [gp $p capturing_point]] }
close $fh
puts "O3 ENDS [sizeof_collection $ps]"
report_timing -late -max_paths 400 -nworst 1 -unique_pins -max_slack 0.005 -path_type full_clock -net -format {instance cell pin arc fanout load slew delay arrival} > out/paths.rpt
puts O3_STA_DONE
exit
