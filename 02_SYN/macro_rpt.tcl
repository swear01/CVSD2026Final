# Post-synthesis macro-arc report (read-only): usage  dc_shell -f macro_rpt.tcl  in 02_SYN after a syn.tcl run (reads Netlist/SCE_syn.ddc)
set search_path       ". /path/to/cell_library/SynopsysDC/db /path/to/cell_library/SynopsysDC/db ../sram_1024x8_t13 ../sram_8192x8_t13  $search_path ../ ./"
set target_library    "slow.db sram_1024x8_t13_slow_syn.db sram_8192x8_t13_slow_syn.db"
set link_library      "* $target_library dw_foundation.sldb"
read_ddc ./Netlist/SCE_syn.ddc
current_design SCE
set m [get_cells -hier * -filter "ref_name =~ sram_*"]
echo "macros: [sizeof_collection $m]"
set out ./Report/macro_arcs.rpt
redirect $out {echo "== SRAM pins =="}
foreach pt {A CEN WEN D} {
    foreach dly {max min} {
        redirect -append $out {echo "---- $pt $dly (worst of all macros) ----"}
        set pins [get_pins -quiet -of_objects $m -filter "name =~ ${pt}\[*\] || name == $pt"]
        if {[sizeof_collection $pins] > 0} { redirect -append $out {report_timing -delay_type $dly -to $pins -max_paths 1 -nworst 1 -path_type full_clock_expanded} }
    }
}
redirect -append $out {echo "---- Q -> iqr/pqr (max) ----"}
set qp [get_pins -quiet -of_objects $m -filter "name =~ Q\[*\]"]
redirect -append $out {report_timing -delay_type max -from $qp -max_paths 1}
redirect -append $out {report_timing -delay_type min -from $qp -max_paths 1}
redirect -append $out {echo "---- macro CLK pulse width / transition ----"}
redirect -append $out {report_constraint -min_pulse_width -all_violators}
redirect -append $out {report_constraint -max_transition -all_violators}
redirect -append $out {report_clock_gating -ungated}
exit
