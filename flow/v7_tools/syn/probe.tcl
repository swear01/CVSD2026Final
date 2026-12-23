# quick look: one compile with hierarchy kept, worst paths per endpoint bus
set_host_options -max_cores 8
set search_path "/path/to/cell_library/SynopsysDC/db ../sram $search_path ./"
set target_library "slow.db sram_1024x8_t13_slow_syn.db"; set link_library "* $target_library dw_foundation.sldb"; set synthetic_library dw_foundation.sldb
set_app_var sh_continue_on_error true
read_file -format sverilog flist.sv
elaborate SCE; current_design SCE; link; uniquify
source SCE_dc.sdc
set_clock_gating_style -sequential_cell latch -positive_edge_logic {integrated:TLATNCAX12} -control_point none -minimum_bitwidth 4 -max_fanout 32
set_dont_use [get_lib_cells */TLATNTSCA*]
if {[info exists ::env(UNC)]} {set_clock_uncertainty -setup $::env(UNC) [get_clocks i_clk]}
set_critical_range 0.3 [current_design]
if {[info exists ::env(FLAT)]} {compile_ultra -gate_clock} else {compile_ultra -gate_clock -no_autoungroup}
report_area -hierarchy > area.rpt
report_qor > qor.rpt
report_timing -max_paths 3000 -nworst 1 -slack_lesser_than 0 -path end -nosplit > ends.rpt
report_timing -max_paths 40 -nworst 1 -nosplit > paths.rpt
report_reference -hierarchy > ref.rpt
write -format ddc -hierarchy -output probe.ddc
exit
