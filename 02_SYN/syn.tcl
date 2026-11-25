# [course template lines removed]
link

# [course template lines removed]

### YOU CAN ONLY MODIFY HERE ###
# [course template lines removed]
set_max_area 0
set_dont_use [get_lib_cells slow/TLATNTSCA*]
set_clock_gating_style -sequential_cell latch -positive_edge_logic integrated -control_point none -max_fanout 16 -minimum_bitwidth 3
compile_ultra -gate_clock
compile_ultra -incremental
compile_ultra -incremental
compile_ultra -incremental
optimize_netlist -area
compile_ultra -incremental
compile_ultra -incremental
optimize_netlist -area
compile_ultra -incremental
compile_ultra -incremental
compile_ultra -incremental
compile_ultra -incremental
set_critical_range 0.1 [current_design]
compile_ultra -incremental
compile_ultra -incremental
compile_ultra -incremental
### END MODIFIABLE ###

# [course template lines removed]

exit
