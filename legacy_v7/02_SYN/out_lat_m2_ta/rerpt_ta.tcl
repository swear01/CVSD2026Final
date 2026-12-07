# rerpt_ta.tcl: re-report the lat_m2 DC netlist (the one APR used) under the TA SDC: hold uncertainty 0.1, no path exceptions.
set search_path ". /path/to/cell_library/SynopsysDC/db ../sram_1024x8_t13 ../sram_8192x8_t13 $search_path ../ ./"
set target_library "slow.db sram_1024x8_t13_slow_syn.db sram_8192x8_t13_slow_syn.db"
set link_library   "* $target_library dw_foundation.sldb"
set synthetic_library "dw_foundation.sldb"
read_ddc Netlist/SCE_syn.ddc
current_design SCE
link
reset_design
set enable_recovery_removal_arcs true
source -echo -verbose ./SCE_dc_ta.sdc
# mapped-name equivalents of the RTL-name per-pin setup tightenings in SCE_dc.sdc (clocked_on pins no longer exist)
set_clock_uncertainty -setup 0.15 [get_pins -quiet -hierarchical ML_reg*/CK]
set_clock_uncertainty -setup 0.12 [get_pins -quiet -hierarchical mnr_reg*/CK]
set _fam {}
foreach_in_collection c [get_cells -hierarchical -filter "is_sequential==true"] {
    if {[regsub {_reg.*$} [get_object_name $c] {} b]} { lappend _fam $b }
}
foreach f [lsort -unique $_fam] {
    set c [get_cells -quiet -hierarchical "${f}_reg*"]
    if {[sizeof_collection $c] > 0} { group_path -name g_$f -to $c }
}
group_path -name g_mnr -critical_range 0.1 -to [get_cells -quiet -hierarchical mnr_reg*]
group_path -name g_tsR -critical_range 0.05 -to [get_cells -quiet -hierarchical tsR_reg*]
set _eck [get_pins -quiet -of [get_cells -quiet -hierarchical -filter "ref_name=~TLATNCA*"] -filter "lib_pin_name==ECK"]
if {[sizeof_collection $_eck] > 0} { set_ideal_network $_eck }
sh mkdir -p Report_ta
report_exceptions > Report_ta/exceptions.txt
report_clock -skew -attributes > Report_ta/clock.txt
check_timing > Report_ta/check_timing.txt
report_timing -delay min -max_paths 10 > Report_ta/SCE_syn.timing_min
report_timing -delay max -max_paths 10 > Report_ta/SCE_syn.timing_max
report_timing -delay max -max_paths 4000 -nworst 1 -path_type end > Report_ta/SCE_syn.endpoints
report_constraint -all_violators -max_delay -min_delay > Report_ta/violators.txt
report_area -hierarchy > Report_ta/SCE_syn.area
exit
