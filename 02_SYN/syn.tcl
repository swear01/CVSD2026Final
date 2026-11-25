# [course template lines removed]
if {[info exists ::env(CORES)] && $::env(CORES) ne ""} { set_host_options -max_cores $::env(CORES) } ;# tools/syn.sh CORES=n

# [course template lines removed]

set search_path       ". /path/to/cell_library/SynopsysDC/db /path/to/cell_library/SynopsysDC/db ../sram_1024x8_t13 ../sram_8192x8_t13  $search_path ../ ./"
# [course template lines removed]
link

set enable_recovery_removal_arcs true ;# time the rq_p -> p/dn async reset release
# [course template lines removed]
if {[info exists ::env(EXTRA_SDC)] && $::env(EXTRA_SDC) ne ""} { source -echo $::env(EXTRA_SDC) } ;# diagnostics only (tools/syn.sh EXTRA_SDC=...)

set_clock_uncertainty -setup 0.11 [get_clocks i_clk] ;# DC-only over-constraint, reset to 0.1 before the reports
set _s1 {}
foreach_in_collection _p [get_pins -quiet -hierarchical sL_r_reg*/clocked_on] { if {[regexp {^sL_r_reg\[1\]\[} [get_object_name $_p]]} { lappend _s1 [get_object_name $_p] } }
if {[llength $_s1] > 0} { set_clock_uncertainty -setup 0.13 [get_pins $_s1] }
puts "H178 sL_r[1] pins: [llength $_s1]"
# one path group per register family (all sequential base names) so DC optimizes each family's worst path, not just the global worst
set _fam {}
foreach_in_collection c [get_cells -hierarchical -filter "is_sequential==true"] {
    set n [get_object_name $c]
    if {[regsub {_reg.*$} $n {} b]} { lappend _fam $b }
}
foreach f [lsort -unique $_fam] {
    set c [get_cells -quiet -hierarchical "${f}_reg*"]
    if {[sizeof_collection $c] > 0} { group_path -name g_$f -to $c }
}
set compile_enable_register_merging false
group_path -name g_mnr -critical_range 0.25 -to [get_cells -quiet -hierarchical mnr_reg*] ;# the sync-reset p/dn re-map left 250 mnr endpoints at -0.01/-0.02 (sr_a); 0 VIOLATED with this (sr_c)
group_path -name g_tsR -critical_range 0.05 -to [get_cells -quiet -hierarchical tsR_reg*] ;# with clock gating g_tsR missed by -0.00x (host3 cg_c); 0 VIOLATED with this (cg_f)

foreach _g {tpP bl st sL_r ia bcol pc} { group_path -name g_$_g -critical_range 0.4 -to [get_cells -quiet -hierarchical ${_g}_reg*] }
# hand-instantiated ICGs of the latch file (RTL u_fcg): keep them, and time their ECK nets as ideal clock nets from the first compile
set _fcg [get_cells -quiet -hierarchical *u_fcg*]
if {[sizeof_collection $_fcg] > 0} {
    set_dont_touch $_fcg
    set_ideal_network [get_pins -of $_fcg -filter "lib_pin_name==ECK"]
}
# [course template lines removed]
set_max_area 0   ;# -0.4k alone; with autoungroup + extra area pass: -13.1k at 1.9 (fl_best)
# [course template lines removed]
# RTL-level clock gating: DC turns enable flops into integrated latch gates (TLATNCA, no scan input), at most 16 flops each
set_dont_use [get_lib_cells slow/TLATNTSCA*]
set_clock_gating_style -sequential_cell latch -positive_edge_logic integrated -control_point none -max_fanout 16 -minimum_bitwidth 3
compile_ultra -gate_clock ;# autoungroup on: -9.4k vs -no_autoungroup at 1.9
# The gated clock nets belong to the ideal clock network like i_clk (pre-CTS; set_dont_touch_network keeps the gates at X2).
# Without this the SDF charges each TLATNCAX2 for its whole unbuffered ECK load ([lib value]-[lib value] ns at 1.83) and the gate sim fails;
# with it the gate's CK->ECK is [lib value] ns. ICG_SKEW=<ns> also times the gated sinks with that much extra clock latency.
set _eck [get_pins -quiet -of [get_cells -quiet -hierarchical -filter "ref_name=~TLATNCA*"] -filter "lib_pin_name==ECK"]
if {[sizeof_collection $_eck] > 0} {
    set_ideal_network $_eck
    if {[info exists ::env(ICG_SKEW)]} { set_clock_latency [expr {0.5 + $::env(ICG_SKEW)}] [get_pins -of [get_nets -of $_eck] -filter "direction==in"] }
}
# FAST=1 (exploration): stop after the second optimize_netlist (235 past runs: ~80% of full-flow time, area within 0.04% p90 when timing-clean) and
# skip all incremental passes when the first compile misses by more than 0.20 ns (235 past host3 runs: 16 such, none ended within 0.02 of closing).
# Not for deliverables: the last passes fix hold.
set FAST [expr {[info exists ::env(FAST)] && $::env(FAST) ni {"" 0}}]
set _wns0 [get_attribute [get_timing_paths -max_paths 1] slack]
if {$FAST && $_wns0 < -0.20} {
    puts "FAST: dead run, WNS $_wns0 after the first compile; no incremental passes"
} else {
compile_ultra -incremental ;# two incremental passes clean up the last few ps of slack (one pass leaves -0.01)
compile_ultra -incremental
compile_ultra -incremental
optimize_netlist -area   ;# area recovery at unchanged timing: -20.3k on final-int2 at 2.0 (WNS 0.00, hold +0.07)
compile_ultra -incremental
compile_ultra -incremental
optimize_netlist -area
if {!$FAST} {
compile_ultra -incremental
compile_ultra -incremental
compile_ultra -incremental
compile_ultra -incremental
set_critical_range 0.1 [current_design]
compile_ultra -incremental
compile_ultra -incremental
compile_ultra -incremental ;# last pass leaves hold fixing in place
}
}

# hold fix for the direct i_in_data -> in_d flops (set_fix_hold leaves them at -0.03): one buffer per D pin
foreach_in_collection _p [get_pins -quiet {in_d_reg*/D}] { insert_buffer $_p BUFX2 }
# ivR_reg/D (GPT27 3.4): buffer only when its hold is negative without it (it costs ivR -0.06 setup otherwise)
if {[get_attribute [get_timing_paths -delay_type min -to ivR_reg/D] slack] < 0.0} { insert_buffer [get_pins ivR_reg/D] BUFX2; echo "NB ivR buffer inserted" }

set_clock_uncertainty -setup 0.1 [get_clocks i_clk]
if {[llength $_s1] > 0} { set_clock_uncertainty -setup 0.1 [get_pins $_s1] }
# DC-only margins back to the TA 0.10 for the reports and write_sdc: the SEQGEN clocked_on pins have migrated to the mapped CK pins, so reset those by name too
foreach _r {sL_r mnr} { set_clock_uncertainty -setup 0.1 [get_pins -quiet -hierarchical ${_r}_reg*/clocked_on]; set_clock_uncertainty -setup 0.1 [get_pins -quiet -hierarchical ${_r}_reg*/CK] }
# [course template lines removed]
report_timing -delay max -max_paths 4000 -nworst 1 -path_type end > "./Report/${DESIGN}_syn.endpoints"
# [course template lines removed]

exit
