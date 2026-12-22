# pulse.tcl : pulse-width and period check of the tool at the simulation period, on the saved final layout (it is only read). env RUN = run directory, PC = first period to try, PMAX = last one.
# The export checks these at CYCLE 2.90; the low-pulse number in V7 PERIOD can read 0.010 too high (backend, 12/23), so the reported period needs this check.
source $::env(RUN)/DBS/final; setMultiCpuUsage -localCpu $::env(CPUS); extractRC; set_analysis_view -setup {av_max} -hold {av_min av_max}
for {set q [expr {round($::env(PC)*50)}]} {$q <= round($::env(PMAX)*50)} {incr q} { set p [format %.2f [expr {$q/50.0}]]
  set_interactive_constraint_modes [all_constraint_modes -active]
  create_clock [get_ports i_clk] -name i_clk -period $p -waveform [list 0 [expr {$p/2.0}]]; set_clock_uncertainty 0 [get_clocks i_clk]; set_propagated_clock [all_clocks]
  set_interactive_constraint_modes {}
  report_min_pulse_width -violation_only > pulse_$p.rpt; report_constraint -all_violators -check_type {pulse_width clock_period} > clock_$p.rpt
  set f [open pulse_$p.rpt]; set a [read $f]; close $f; set f [open clock_$p.rpt]; set b [read $f]; close $f
  set ok [expr {[string match "*No violating Checks*" $a] && [regexp -all {No (?:paths|violating)} $b] == 2}]
  puts "V7 PULSECHK $p [expr {$ok ? "clean" : "VIOL"}]"; flush stdout; if {$ok} break }
puts "V7 PULSECHK done"; exit
