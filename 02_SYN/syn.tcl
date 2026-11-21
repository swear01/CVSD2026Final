# [course template lines removed]

set search_path       ". /path/to/cell_library/SynopsysDC/db /path/to/cell_library/SynopsysDC/db ../sram_1024x8_t13 ../sram_8192x8_t13  $search_path ../ ./"
# [course template lines removed]
link

set enable_recovery_removal_arcs true ;# time the rq_p -> p/dn async reset release
# [course template lines removed]
if {[info exists ::env(EXTRA_SDC)] && $::env(EXTRA_SDC) ne ""} { source -echo $::env(EXTRA_SDC) } ;# diagnostics only (tools/syn.sh EXTRA_SDC=...)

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
group_path -name g_mnr -critical_range 0.1 -to [get_cells -quiet -hierarchical mnr_reg*] ;# the sync-reset p/dn re-map left 250 mnr endpoints at -0.01/-0.02 (sr_a); 0 VIOLATED with this (sr_c)

# [course template lines removed]
set_max_area 0   ;# -0.4k alone; with autoungroup + extra area pass: -13.1k at 1.9 (fl_best)
# [course template lines removed]
compile_ultra    ;# autoungroup on: -9.4k vs -no_autoungroup at 1.9
compile_ultra -incremental ;# two incremental passes clean up the last few ps of slack (one pass leaves -0.01)
compile_ultra -incremental
optimize_netlist -area   ;# area recovery at unchanged timing: -20.3k on final-int2 at 2.0 (WNS 0.00, hold +0.07)
compile_ultra -incremental
optimize_netlist -area
compile_ultra -incremental
compile_ultra -incremental
set_critical_range 0.1 [current_design]
compile_ultra -incremental
compile_ultra -incremental ;# last pass leaves hold fixing in place

# hold fix for the direct i_in_data -> in_d flops (set_fix_hold leaves them at -0.03): one buffer per D pin
foreach_in_collection _p [get_pins -quiet {in_d_reg*/D ivR_reg/D}] { insert_buffer $_p BUFX2 }

# [course template lines removed]
report_timing -delay max -max_paths 4000 -nworst 1 -path_type end > "./Report/${DESIGN}_syn.endpoints"
# [course template lines removed]

exit
