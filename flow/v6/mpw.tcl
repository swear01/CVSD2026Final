source 04_APR/final
proc go {tag} { foreach {n c} {mpw "report_min_pulse_width" mpwv "report_min_pulse_width -violation_only" con "report_constraint -all_violators -check_type {pulse_width clock_period}" cp "report_constraint -check_type clock_period -max_slack 100"} { if {[catch {redirect $tag.$n.rpt $c} m]} { puts "MPW $tag $n ERR $m" } else { puts "MPW $tag $n ok" } } }
setAnalysisMode -checkType setup
go p2900
set_interactive_constraint_modes [all_constraint_modes -active]
create_clock -name i_clk -period 1.6 [get_ports i_clk]; set_propagated_clock [get_clocks i_clk]; set_clock_uncertainty 0.1 [get_clocks i_clk]
go p1600
exit
