# antenna repair on the routed layout, before fillers and exports. NanoRoute can report 0 antenna violations where verifyProcessAntenna still finds one on an SRAM pin
# (seen on gu_v77 ia[47], g16b copy pad[21]), so the check here is verifyProcessAntenna. Step 1: reroute only the nets found, router limit tightened (ANTF 0.7).
# Step 2: diode at the pins that are left. Runs by itself after the post-route loop, or FROM=antfix on DBS/pr.
proc antlist {} { clearDrc; verifyProcessAntenna -report out/rep_ant.rpt -error 1000; set f [open out/rep_ant.rpt]; set r {}; set n ""
  while {[gets $f l] >= 0} { if {[regexp {^(\S+) \(\d+\)\s*$} $l -> n]} continue; if {[regexp {^  (\S+)\s+\((\S+)\) (\S+)\s*$} $l -> i m p]} {lappend r [list $n $i $m $p]} }
  close $f; clearDrc; return [lsort -unique $r] }
proc antfix {} { set a [antlist]; puts "V7 ANT start [llength $a] pins: $a"; if {![llength $a]} return
  setNanoRouteMode -routeInsertAntennaDiode true -routeAntennaCellName ANTENNA -drouteFixAntenna true -drouteAntennaFactor [envd ANTF 0.7]
  set ns [lsort -unique [lmap x $a {lindex $x 0}]]; foreach n $ns { editDelete -net $n -type Signal }
  if {[catch {ecoRoute} e]} {puts "V7 ANT ecoRoute $e"}; extractRC; set a [antlist]; puts "V7 ANT after reroute [llength $a] pins: $a drc [ndrc] guide [wns] hold [hwns]"
  if {[llength $a]} { foreach x $a { lassign $x n i m p; if {[catch {attachDiode -diodeCell ANTENNA -pin $i $p} e]} {puts "V7 ANT diode $i $p: $e"} else {puts "V7 ANT diode at $i $p"} }
    refinePlace; catch {ecoRoute} ; extractRC; set a [antlist]; puts "V7 ANT after diodes [llength $a] pins: $a drc [ndrc] guide [wns] hold [hwns]" }
  setNanoRouteMode -drouteAntennaFactor 1.0
  if {[ndrc] > 0} { ecoRoute -fix_drc; extractRC; puts "V7 ANT after drc repair [llength [antlist]] pins drc [ndrc]" }; tsum antfix }
