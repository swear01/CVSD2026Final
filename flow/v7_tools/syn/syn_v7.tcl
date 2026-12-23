# v7 DC recipe. Knobs come from the environment (set by run_syn.sh):
#   RETIME  0 = no retiming | 1 = compile_ultra -retime then RT_ITERS incremental retime passes
#   RT_ITERS number of incremental -retime passes (default 6)
#   UNC     setup uncertainty during compile only (restored to 0.1 before reports); default 0.1 = course value
#   CG      1 = clock gating with latch ICGs (TLATNCAX12), 0 = off
#   CRIT    critical range for the incremental passes
#   NOMERGE name globs of flops that are not merged (default icen_reg*)
#   BLKGRP  1 = path group per block (see below)
#   QUICK   1 = one compile_ultra pass only (flow rehearsal)
#   HIER    1 = keep the RTL hierarchy (area by block)
#   MAXCORES  dc multicore threads
proc envd {n d} { expr {[info exists ::env($n)] ? $::env($n) : $d} }
sh mkdir -p Netlist Report
# [course template lines removed]
set search_path ". ../sram_1024x8_t13 ../sram_8192x8_t13 $search_path"
set target_library "slow.db sram_1024x8_t13_slow_syn.db sram_8192x8_t13_slow_syn.db"
# [course template lines removed]
set DESIGN SCE
set hdlin_translate_off_skip_text TRUE
set edifout_netlist_only TRUE
# [course template lines removed]
set_host_options -max_cores [envd MAXCORES 4]
# [course template lines removed]
if {![link]} { puts "V7SYN FATAL link failed (read_file builds only default parameter values)"; exit 3 }
if {[sizeof_collection [get_cells -hierarchical -filter "ref_name==sram_1024x8_t13"]] != [envd NSRAM 32]} { puts "V7SYN FATAL macro count"; exit 3 }
# [course template lines removed]
if {[envd CG 1]} {
  set_dont_use [get_lib_cells */TLATNTSCA*]
  set_clock_gating_style -sequential_cell latch -positive_edge_logic {integrated:TLATNCAX12} -control_point none -minimum_bitwidth 4 -max_fanout 32
}
# u_meet stays ungated: gated best/run feedback failed in SDF simulation
set nog [get_cells -quiet -hierarchical -filter "full_name=~u_meet/* && is_sequential==true"]
puts "V7SYN ungated u_meet registers [sizeof_collection $nog]"
if {[sizeof_collection $nog]} {set_clock_gating_objects -exclude $nog}
# duplicated launch flops that must stay separate (one per SRAM); NOMERGE = list of name globs
foreach g [envd NOMERGE {icen_reg*}] { set c [get_cells -quiet -hierarchical $g]; if {[sizeof_collection $c]} {set_register_merging $c false}; puts "V7SYN NOMERGE $g [sizeof_collection $c]" }
# [course template lines removed]
set unc [envd UNC 0.1]
set_critical_range [envd CRIT0 0.40] [current_design]
set_clock_uncertainty -setup $unc [get_clocks i_clk]
# BLKGRP 1 = one path group per block of the endpoint, so that one bad block does not stop DC from optimising the others (priority only; removed before reports)
set blk {u_bt u_meet u_dp}
if {[envd BLKGRP 0]} { foreach b $blk { set q [filter_collection [all_registers -edge_triggered] "full_name=~$b/*"]
  set d [get_pins -quiet -of_objects $q -filter "direction==in"]; puts "V7SYN GROUP $b regs [sizeof_collection $q] pins [sizeof_collection $d]"; group_path -name g_$b -to $d -critical_range [envd CRIT0 0.40] } }
set cg [expr {[envd CG 1] ? "-gate_clock" : ""}]
if {[envd HIER 0]} {append cg " -no_autoungroup"}
set rt [envd RETIME 0]
if {[envd QUICK 0]} { eval compile_ultra $cg } else {
eval compile_ultra $cg -timing_high_effort_script
if {$rt} {
  for {set i 0} {$i < [envd RT_ITERS 6]} {incr i} { compile_ultra -incremental -retime }
  set_critical_range [envd CRIT 0.05] [current_design]
  for {set i 0} {$i < [envd RT_ITERS 6]} {incr i} { compile_ultra -incremental -retime }
} else {
  set_critical_range [envd CRIT 0.05] [current_design]
  compile_ultra -incremental
}
compile_ultra -incremental -area_high_effort_script
}
# hold on gated-clock enables (same intent as v6), harmless when there is no ICG
# flop clocked by i_clk directly -> flop behind an ICG (its clock is ~[lib value] ns later in the gate-level simulation), in every level of hierarchy; latches excluded
proc v7_hold {} {
  set eck [get_pins -quiet -hierarchical -filter "name==ECK"]; if {![sizeof_collection $eck]} {puts "V7SYN HOLD no ICG"; return}
  set gated [filter_collection [get_cells -quiet -of_objects [all_fanout -flat -endpoints_only -from $eck]] "is_sequential==true && ref_name!~TLAT*"]
  set free [remove_from_collection [filter_collection [all_registers -edge_triggered] "ref_name!~TLAT* && ref_name!~sram*"] $gated]
  puts "V7SYN HOLD free [sizeof_collection $free] gated [sizeof_collection $gated]"
  set_min_delay 0.55 -from $free -to $gated
}
v7_hold
compile -incremental_mapping -only_hold_time
reset_path -from [all_registers] -to [all_registers]
# [course template lines removed]
if {[envd BLKGRP 0]} { foreach b $blk { puts "V7SYN GROUPWNS $b [get_attribute [get_timing_paths -group g_$b] slack]" }; puts "V7SYN GROUPWNS rest [get_attribute [get_timing_paths -group i_clk] slack]"
  foreach b $blk { remove_path_group g_$b } }
# [course template lines removed]
report_timing -delay min -max_paths 10 > Report/${DESIGN}_syn.timing_min
report_timing -delay max -max_paths 10 > Report/${DESIGN}_syn.timing_max
report_timing -delay max -max_paths 4000 -nworst 1 -slack_lesser_than 0 -path end -nosplit > Report/ends.rpt
report_area -hierarchy > Report/${DESIGN}_syn.area
report_qor > Report/qor.rpt
report_timing -delay max -max_paths 20 -nworst 1 -path end > Report/top20_endpoints.rpt
report_timing -delay max -max_paths 20 -nworst 1 -nosplit -input_pins > Report/top20_paths.rpt
report_reference -hierarchy > Report/reference.rpt
report_power -hier > Report/power.rpt
# [course template lines removed]
write -format ddc -hierarchy -output Netlist/${DESIGN}_syn.ddc
write -format verilog -hierarchy -output Netlist/${DESIGN}_syn.v
write_sdf -version 2.1 -context verilog -load_delay cell Netlist/${DESIGN}_syn.sdf
write_sdc -version 1.8 Netlist/${DESIGN}_syn.sdc
exit
