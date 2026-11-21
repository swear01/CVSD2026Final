# standalone kernel synthesis at the SCE flow's corner and constraints: TOP=<module> CYCLE=<ns> dc_shell -f ksyn.tcl
set search_path ". /path/to/cell_library/SynopsysDC/db $search_path"
set target_library "slow.db"
# [course template lines removed]
set TOP $::env(TOP)
read_file -format sverilog $::env(SRC)
current_design $TOP
link
create_clock -period $::env(CYCLE) [get_ports clk]
set_dont_touch_network [get_clocks clk]
set_fix_hold [get_clocks clk]
set_ideal_network [get_ports clk]
set_clock_uncertainty -setup 0.1 [get_clocks clk]
set_clock_uncertainty -hold 0.05 [get_clocks clk]
set_clock_latency 0.5 [get_clocks clk]
set_input_delay -max 1 -clock clk [remove_from_collection [all_inputs] [get_ports clk]]
set_input_delay -min 0 -clock clk [remove_from_collection [all_inputs] [get_ports clk]]
set_output_delay 1 -clock clk [all_outputs]
# [course template lines removed]
set_max_area 0
foreach f {H xU xL xR ltlA lruA lrlA bC m_o dir_o} { set c [get_cells -quiet "${f}_reg*"]; if {[sizeof_collection $c]} { group_path -name g_$f -to $c } }
compile_ultra
compile_ultra -incremental
compile_ultra -incremental
optimize_netlist -area
compile_ultra -incremental
report_area > k.area
report_timing -delay max -max_paths 5 -nworst 1 > k.tmax
report_timing -delay max -max_paths 3000 -nworst 1 -path_type end > k.end
report_timing -delay min -max_paths 3 > k.tmin
write -format ddc -hierarchy -output k.ddc
exit
