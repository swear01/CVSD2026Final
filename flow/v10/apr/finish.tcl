# protection of single data cells during repair (POKEEP) ends here, before the final timing, export and save
if {[info exists ::pok] && [llength $::pok]} { set pkn 0; foreach n $::pok { set pki [dbGet -e -p top.insts.name $n]; if {$pki eq ""} {puts "V7 POKEEP $n is gone"; continue}
    foreach pkv {none false} { if {[dbGet $pki.dontTouch] eq "true"} {catch {dbSet $pki.dontTouch $pkv}} }; if {[dbGet $pki.dontTouch] eq "true"} {puts "V7 POKEEP FAIL $n still protected"} else {incr pkn} }
  puts "V7 POKEEP removed from $pkn of [llength $::pok] cells" }
# protection left in the database by an earlier run (POKEEP of a parent): every data cell is released here; clock cells, pairs and antenna diodes keep theirs
set pkl {}; foreach pki [dbGet -e -p top.insts.dontTouch true] { set n [lindex [dbGet $pki.name] 0]; if {[regexp {(^|/)CTS_|V7_PAIR|clk_gate|/latch$|^DIODE|FE_USK} $n] || [dbGet $pki.cell.name] eq "ANTENNA"} continue
  foreach pkv {none false} { if {[dbGet $pki.dontTouch] eq "true"} {catch {dbSet $pki.dontTouch $pkv}} }; lappend pkl "$n[expr {[dbGet $pki.dontTouch] eq "true" ? {:FAIL} : {}}]" }
puts "V7 POKEEP released from the parent run: [llength $pkl] cells: $pkl"
# sign-off export of the design in memory: course SDC with CYCLE SIGC (default 2.90), SI on, no path groups, propagated clock
groups 0
# TA #991015 (A48): target slacks are for optimisation only, back to 0 before every final report, SDF, export and the saved database
setOptMode -setupTargetSlack 0 -holdTargetSlack 0
puts "V7 TARGETSLACK setup [getOptMode -setupTargetSlack -quiet] hold [getOptMode -holdTargetSlack -quiet]"
setExtractRCMode -engine postRoute -coupled true; setSIMode -reset; si_on
update_constraint_mode -name func_mode -sdc_files [list [file normalize SCE_sign.sdc]]
set_interactive_constraint_modes [all_constraint_modes -active]
set_propagated_clock [all_clocks]
set_interactive_constraint_modes {}
set_analysis_view -setup {av_max} -hold {av_min av_max}
deleteEmptyModule
# names of nets in one module that differ only in upper/lower case are one net for a SPICE-based LVS: rename one of each pair in the database before it is saved and exported
proc case_fix {} { set k 0; set tf out/case_test.v; saveNetlist $tf -excludeLeafCell; catch {exec /usr/bin/python3 -I /var/tmp/v7host6/casechk.py $tf} r; file delete $tf; if {![regexp {PASS|CHECK} $r]} {error "casechk: $r"}
  foreach l [split $r "\n"] { if {![string match "CASEPAIR *" $l]} continue; set v [lassign [split $l] - mod kind]; if {$kind ne "net"} {puts "V7 CASE FAIL $l"; continue}
    set pre ""; if {$mod ne [dbGet top.name]} { set c [get_cells -quiet -hier -filter "ref_name==$mod"]; if {[sizeof_collection $c] != 1} {puts "V7 CASE FAIL $l: module used [sizeof_collection $c] times"; continue}; set pre "[get_object_name $c]/" }
    set left [llength $v]; foreach n $v { if {$left < 2} break; set p [dbGet -e top.nets.name $pre$n -p]; if {$p eq "" || ($pre eq "" && [dbGet -e top.terms.name $n] ne "")} continue
      set new ${n}_u; while {[dbGet -e top.nets.name $pre$new] ne "" || [sizeof_collection [get_nets -quiet $pre$new]]} {append new u}
      set a [list [llength [dbGet -e $p.wires]] [llength [dbGet -e $p.vias]] [llength [dbGet -e $p.instTerms]]]
      if {[catch {rename_obj $pre$n $new} e]} {puts "V7 CASE $pre$n not renamed: $e"; continue}
      set q [dbGet -e top.nets.name $pre$new -p]; set b [list [llength [dbGet -e $q.wires]] [llength [dbGet -e $q.vias]] [llength [dbGet -e $q.instTerms]]]; incr k; incr left -1
      puts "V7 CASE [expr {$q ne "" && $a eq $b ? "OK" : "FAIL"}] $pre$n -> $pre$new wires/vias/pins $a -> $b" }
    if {$left > 1} {puts "V7 CASE FAIL $l still there"} }
  puts "V7 CASE done, $k renamed" }
if {[catch case_fix ce]} { puts "V7 CASE FAIL $ce" }
addFiller -cell {FILL64 FILL32 FILL16 FILL8 FILL4 FILL2 FILL1} -prefix FILLER
clearDrc; saveDesign DBS/final
set mb 0; set ml {}; foreach mf [glob -nocomplain DBS/final.dat/*.mode] { set mh [open $mf]; foreach l [split [read $mh] "\n"] { if {[regexp -nocase {(setup|hold)_?target_?slack\s+\{?([-0-9.e]+)} $l -> - v]} { lappend ml [string trim $l]; if {$v != 0} {incr mb} } }; close $mh }
puts "V7 MODECHK [expr {$mb == 0 ? "PASS" : "FAIL"}] target slack lines in the saved final database: $ml"
extractRC
timeDesign -postRoute -prefix SCE_postRoute -outDir out/timingReports
timeDesign -postRoute -hold -prefix SCE_postRoute -outDir out/timingReports
report_min_pulse_width -violation_only > out/min_pulse_width.rpt
report_constraint -all_violators -check_type {pulse_width clock_period} > out/clock_checks.rpt
report_path_groups > out/path_groups.rpt
puts "V7 SIGN period [lindex [get_property [get_clocks i_clk] period] 0] unc [lindex [get_property [get_clocks i_clk] setup_uncertainty] 0] setup [sl -late] hold [sl -early]"
summaryReport -noHtml -outfile out/summaryReport.rpt
clearDrc; verify_drc -limit 1000 -report out/SCE.geom.rpt
clearDrc; verifyConnectivity -type all -error 1000 -warning 1000 -report out/SCE.conn.rpt
clearDrc; verifyProcessAntenna -report out/SCE.antenna.rpt -error 1000
clearDrc; checkPlace out/checkplace.rpt
saveNetlist out/SCE_pr.v -excludeCellInst {FILL64 FILL32 FILL16 FILL8 FILL4 FILL2 FILL1 ANTENNA}
saveNetlist out/SCE_pg.v -phys -excludeLeafCell -exportTopPGNets
defOut -floorplan -netlist -routing out/geometry_final.def
# same views for reports, SDF and the saved database: no set_analysis_view here
write_sdf -max_view av_max -min_view av_min out/SCE_pr.sdf
puts "V7 NOGDS the GDS is written at home (home_gds.sh)"
# guide at the simulation period, uncertainty 0 (measurement only, after every export)
set_analysis_view -setup {av_max} -hold {av_min av_max}
set_interactive_constraint_modes [all_constraint_modes -active]
create_clock [get_ports i_clk] -name i_clk -period $::P -waveform [list 0 [expr {$::P/2.0}]]; set_clock_uncertainty 0 [get_clocks i_clk]; set_propagated_clock [all_clocks]
set_interactive_constraint_modes {}
set ::unc 0.0; tsum FINAL; worst final 100
# smallest reportable period (multiple of 0.02, TA A54) at which this netlist closes: setup of every path type, outputs, hold and SRAM pulse; SDF and layout do not change
set PO $::P; set mg [envd CLOSEMG 0.004]
for {set q [expr {round([envd SWEEPFROM [expr {$PO-0.04}]]*50)}]} {$q <= 100} {incr q} {
  set ::P [expr {$q/50.0}]; set_interactive_constraint_modes [all_constraint_modes -active]
  create_clock [get_ports i_clk] -name i_clk -period $::P -waveform [list 0 [expr {$::P/2.0}]]; set_clock_uncertainty 0 [get_clocks i_clk]; set_propagated_clock [all_clocks]
  set_interactive_constraint_modes {}
  set a [sl -late -to [all_registers]]; set b [icge]; set o [expr {[sl -late -to [all_outputs]]+1.0}]; set l [low]; set h [hwns]
  report_min_pulse_width -violation_only > out/pulse_$::P.rpt; set fp [open out/pulse_$::P.rpt]; set pw [expr {[string match "*No violating Checks*" [read $fp]] ? "clean" : "VIOL"}]; close $fp
  puts [format "V7 PERIOD %.2f reg %+.3f icgE %+.3f out %+.3f low %.3f pulse %s hold(unc 0) %+.3f" $::P $a $b $o $l $pw $h]; flush stdout
  if {$a >= $mg && $b >= $mg && $o >= $mg && $l >= 0.895 && $pw eq "clean" && $h >= 0} { puts [format "V7 CLOSE %.2f" $::P]; break } }
# pulse width (high and low), clock period and clock gating checks at the period reported above (or at 1.60 .. last tried)
report_min_pulse_width -violation_only > out/mpw_close.rpt; report_constraint -all_violators -check_type {pulse_width clock_period} > out/cc_close.rpt
puts [format "V7 PULSE at %.2f low %.3f high_min %.3f" $::P [low] [expr {$::P-[lindex [lsort -real [lmap s $::srams { set c [get_pins $s/CLK]; expr {$::P/2.0+[get_property $c arrival_min_rise]-[get_property $c arrival_min_fall]+$::P/2.0} }]] end]}]]
report_constraint -all_violators -check_type clock_gating_setup > out/cg_close.rpt; setAnalysisMode -checkType hold; report_constraint -all_violators -check_type clock_gating_hold > out/cgh_close.rpt
set ::P $PO
set cf [open out/clock_settings.txt w]; foreach v {EARLY OUTINS SRAMEARLY PAIR PAIRLEAF CTSSKEW CCFULL DTGT CKKEEP P} { puts $cf "$v=[envd $v {}]" }; puts $cf "# EARLY, OUTINS, SRAMEARLY: set_ccopt_property -pin <flop>/CK insertion_delay <ns> before clock_opt_design; no set_clock_latency"; close $cf
lows close; clkdump final; file copy -force out/clkcells_tree.txt out/ck_cts.txt; set pf [open out/pair.txt w]; puts $pf [expr {[envd PAIR ""] ne "" ? [join [lrange [split $::env(PAIR) :] 1 2] " "] : "none"}]; close $pf; if {[envd PAIR ""] ne ""} {pair_chk final}
puts "V7 DONE"
exit
