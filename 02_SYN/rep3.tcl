# re-time a CYCLE=x netlist at 1.78 (the shipped period), uncertainty 0.10, 4 significant digits
set search_path ". /path/to/cell_library/SynopsysDC/db /path/to/cell_library/SynopsysDC/db ../sram_1024x8_t13 ../sram_8192x8_t13 $search_path"
set target_library "slow.db sram_1024x8_t13_slow_syn.db sram_8192x8_t13_slow_syn.db"
set link_library "* $target_library dw_foundation.sldb"
read_ddc Netlist/SCE_syn.ddc
current_design SCE
create_clock -period 1.78 [get_ports i_clk]
set_clock_uncertainty -setup 0.1 [get_clocks i_clk]
set_clock_uncertainty -hold 0.1 [get_clocks i_clk]
foreach _p {sL_r_reg*/clocked_on sL_r_reg*/CK mnr_reg*/clocked_on mnr_reg*/CK} { set_clock_uncertainty -setup 0.1 [get_pins -quiet -hierarchical $_p] }
report_constraint -all_violators -max_delay -significant_digits 4 > Report/rep3_setup.txt
report_constraint -all_violators -min_delay -significant_digits 4 > Report/rep3_hold.txt
report_timing -delay max -max_paths 3 -significant_digits 4 > Report/rep3_max.txt
exit
