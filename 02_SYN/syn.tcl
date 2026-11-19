# [course template lines removed]

set search_path       ". /path/to/cell_library/SynopsysDC/db /path/to/cell_library/SynopsysDC/db ../sram_1024x8_t13 ../sram_8192x8_t13  $search_path ../ ./"
# [course template lines removed]
link

# [course template lines removed]
if {[info exists ::env(EXTRA_SDC)] && $::env(EXTRA_SDC) ne ""} { source -echo $::env(EXTRA_SDC) } ;# diagnostics only (tools/syn.sh EXTRA_SDC=...)

# [course template lines removed]
optimize_netlist -area   ;# area recovery at unchanged timing: -20.3k on final-int2 at 2.0 (WNS 0.00, hold +0.07)

# [course template lines removed]
report_timing -delay max -max_paths 4000 -nworst 1 -path_type end > "./Report/${DESIGN}_syn.endpoints"
# [course template lines removed]

exit
