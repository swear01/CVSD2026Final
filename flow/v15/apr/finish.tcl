# LVS: every flop type needs Q and QN (where it has them) connected on at least one instance; stop here if not (DBS/pr is saved, FROM=finish goes on after a repair)
if {[info procs qnunused] eq ""} {puts "V7 QNCHECK FAIL: qnfix.tcl not loaded"; exit 1}
# POKEEP cells saved as dont_touch by an earlier database are released here (pokeep_off only knows the cells of its own run)
set pkl {}; foreach g [envd POKEEP {}] { foreach i [lsearch -all -inline -glob [dbGet top.insts.name] $g] { set x [dbGet -p top.insts.name $i]; if {[dbGet $x.dontTouch] eq "true"} { dbSet $x.dontTouch false; lappend pkl $i } } }; puts "V7 POKEEP released before finish: [llength $pkl] $pkl"
set qnbad [qnunused]; if {[llength $qnbad]} { puts "V7 QNCHECK FAIL $qnbad"; exit 1 }; puts "V7 QNCHECK PASS, types with a QN pin: [qnmasters]"
# sign-off export of the design in memory: course SDC with CYCLE SIGC (default 2.90), SI on, no path groups, propagated clock
groups 0; qcap 0
# TA A48 (#991015): slack targets are allowed only while optimising; back to 0 before the final timing, export and save
setOptMode -setupTargetSlack 0 -holdTargetSlack 0
puts "V7 TARGETSLACK setup [getOptMode -setupTargetSlack -quiet] hold [getOptMode -holdTargetSlack -quiet]"
setExtractRCMode -engine postRoute -coupled true; setSIMode -reset; si_on
update_constraint_mode -name func_mode -sdc_files [list [file normalize SCE_sign.sdc]]
set_interactive_constraint_modes [all_constraint_modes -active]
set_propagated_clock [all_clocks]
set_interactive_constraint_modes {}
set_analysis_view -setup {av_max} -hold {av_min av_max}
# hard limit (main, 12/23): largest SRAM CLK->Q in the SDF <= P - 0.010; above the period VCS drops the read data with no message. Stop here, before fillers and export; DBS/pr is saved
proc qarc {f} { set rc [catch {exec python3 -I qarc.py $::P $f} r]; foreach l [split $r \n] {puts "V7 QARC $l"}; flush stdout; return $rc }
write_sdf -max_view av_max -min_view av_min out/qarc_check.sdf; if {[qarc out/qarc_check.sdf]} {puts "V7 QARC FAIL at $::P"; exit 1}; puts "V7 QARC PASS at $::P"; file delete out/qarc_check.sdf
write_sdc out/qcap_check.sdc; set h [open out/qcap_check.sdc]; set nq [regexp -all -line {^set_max_capacitance} [read $h]]; close $h; file delete out/qcap_check.sdc
puts "V7 QCAP lines left in the sign-off constraints: $nq"; if {$nq} {puts "V7 QCAP FAIL"; exit 1}
deleteEmptyModule
# names of nets in one module that differ only in upper/lower case are one net for a SPICE-based LVS: rename one of each pair in the database before it is saved and exported
proc case_fix {} { set k 0; set tf out/case_test.v; saveNetlist $tf -excludeLeafCell; catch {exec /usr/bin/python3 -I /var/tmp/v7/be/fin/casechk.py $tf} r; file delete $tf; if {![regexp {PASS|CHECK} $r]} {error "casechk: $r"}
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
if {[envd BAND 0]} {source bandchk.tcl; bandstrap_off; band_side_off}
if {[envd BAND 0] && [file exists bandhold.tcl]} {source bandfence.tcl; source bandhold.tcl; bandhold_off}
if {[envd BAND 0] && [file exists bandshift.tcl]} {source bandshift.tcl; bandshift}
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
# band rows (BAND > 0): supply check in the database and, independent of it, from the DEF just written; a fault stops the export (rules e30a90f0, RULING_band.md). Output for the package: out/band_check.txt, out/band_straps.txt
if {[envd BAND 0]} { source bandchk.tcl; bandchk final; if {[file exists bandflops.txt]} {source bandfence.tcl; bandfence_count final}
  set rc [catch {exec python3 -I bandcheck.py out/geometry_final.def $::env(BAND) out/band_straps.txt > out/band_check.txt} e]; set h [open out/band_check.txt]; foreach l [split [read $h] \n] {if {$l ne ""} {puts "V7 $l"}}; close $h; flush stdout
  if {$rc || [envd BANDRING 0]} {puts "V7 BANDCHECK FAIL"; exit 1}; puts "V7 BANDCHECK PASS" }
# same views (setup av_max, hold av_min + av_max) for reports, database and SDF (course announcement 12/19)
write_sdf -max_view av_max -min_view av_min out/SCE_pr.sdf
if {[qarc out/SCE_pr.sdf]} {puts "V7 QARC FAIL at $::P (final SDF)"; exit 1}
streamOut out/SCE.gds -mapFile library/streamOut.map -libName DesignLib -merge {library/gds/tsmc13gfsg_fram.gds sram_1024x8_t13/sram_1024x8_t13.gds} -units 1000 -mode ALL
# guide at the simulation period, uncertainty 0 (measurement only, after every export)
set_analysis_view -setup {av_max} -hold {av_min av_max}
set_interactive_constraint_modes [all_constraint_modes -active]
create_clock [get_ports i_clk] -name i_clk -period $::P -waveform [list 0 [expr {$::P/2.0}]]; set_clock_uncertainty 0 [get_clocks i_clk]; set_propagated_clock [all_clocks]
set_interactive_constraint_modes {}
set ::unc 0.0; tsum FINAL; worst final 100
# smallest reportable period (multiple of 0.02, TA A54) at which this netlist closes: setup of every path type, outputs, hold and SRAM pulse; SDF and layout do not change
set PO $::P; set mg [envd CLOSEMG 0.004]
# the packed SDF holds the delays (crosstalk) of the sign-off clock, not those of the reported period: slack in the SDF view at q = slack at the sign-off clock, uncertainty 0, minus (sign-off period - q)
set fp [open SCE_sign.sdc]; regexp {set\s+CYCLE\s+([0-9.]+)} [read $fp] -> PS; close $fp; set_interactive_constraint_modes [all_constraint_modes -active]
create_clock [get_ports i_clk] -name i_clk -period $PS -waveform [list 0 [expr {$PS/2.0}]]; set_clock_uncertainty 0 [get_clocks i_clk]; set_propagated_clock [all_clocks]
set_interactive_constraint_modes {}
set sr [sl -late -to [all_registers]]; set sg [icge]; set so [expr {[sl -late -to [all_outputs]]+1.0}]; set sh [hwns]; set sm [expr {min($sr,$sg,$so)}]
puts [format "V7 SDFVIEW at %.2f reg %+.4f icgE %+.4f out %+.4f hold %+.4f -> setup needs a period of %.4f or more" $PS $sr $sg $so $sh [expr {$PS-$sm}]]; flush stdout
# starts below the target: a layout optimised at P often closes a step earlier
for {set q [expr {round(($PO-[envd SWEEPLO 0.04])*50)}]} {$q <= 100} {incr q} {
  set ::P [expr {$q/50.0}]; set_interactive_constraint_modes [all_constraint_modes -active]
  create_clock [get_ports i_clk] -name i_clk -period $::P -waveform [list 0 [expr {$::P/2.0}]]; set_clock_uncertainty 0 [get_clocks i_clk]; set_propagated_clock [all_clocks]
  set_interactive_constraint_modes {}
  set a [sl -late -to [all_registers]]; set b [icge]; set o [expr {[sl -late -to [all_outputs]]+1.0}]; set l [low]; set h [hwns]
  # LOWMIN: main's rule since gu_n68 (0.888 here, 0.885 in the simulation, limit 0.887)
  # the tool's own pulse check (SI, separate early / late edges) can be 0.010 stricter than low()
  report_min_pulse_width -violation_only > out/pulse_$::P.rpt; set fp [open out/pulse_$::P.rpt]; set pw [expr {[string match "*No violating Checks*" [read $fp]] ? "clean" : "VIOL"}]; close $fp
  puts [format "V7 PERIOD %.2f reg %+.3f icgE %+.3f out %+.3f low %.3f hold(unc 0) %+.3f pulse %s sdfview %+.3f" $::P $a $b $o $l $h $pw [set sv [expr {$sm-($PS-$::P)}]]]; flush stdout
  if {$a >= $mg && $b >= $mg && $o >= $mg && $l >= [envd LOWMIN 0.895] && $pw eq "clean" && $h >= 0 && $sv >= [envd SDFMG 0.004] && $sh >= 0} { puts [format "V7 CLOSE %.2f" $::P]; break } }
set ::P $PO
puts "V7 DONE"
exit
