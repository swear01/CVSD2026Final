# longslew.tcl: slew limit on the drivers of long signal nets before routing (4d44f7ae). NOT released before the message "slew step wins".
# Use: after ctsopt is saved and before "stage route":  if {[envd LONGSLEW 0] > 0} { source longslew.tcl }    knobs LONGSLEW=0.35 LONGLEN=300
# Rules (e30a90f0): no clock or pair nets, limit not looser than the library, original SDC restored, 0 set_max_transition left in the saved SDC.
if {[envd LONGSLEW 0] > 0} { stage longslew; set lp {}; set ll [envd LONGLEN 300]
  foreach n [dbGet top.nets] { if {[dbGet $n.isClock] || [dbGet $n.isPwrOrGnd] || [dbGet $n.dontTouch] eq "true" || [string match *V7_PAIR* [dbGet $n.name]]} continue; set b [dbGet $n.box]; if {[llength [lindex $b 0]] != 4} continue; lassign [lindex $b 0] x0 y0 x1 y1
    if {$x1-$x0+$y1-$y0 < $ll} continue; foreach t [dbGet -e $n.instTerms] { if {[dbGet $t.isOutput]} { lappend lp [dbGet $t.name] } } }
  proc lsl {lp lim tag} { report_timing -late -to $::sin -max_paths 1 -collection; set k 0; set v {}; foreach p $lp { set s [get_property [get_pins -quiet $p] slew_max_rise]; if {[string is double -strict $s]} { lappend v $s; if {$s > $lim} {incr k} } }; set v [lsort -real $v]; puts "V7 LONGSLEW $tag pins [llength $lp] above $lim: $k median [lindex $v [expr {[llength $v]/2}]] max [lindex $v end] area [stdA]"; flush stdout }
  set lim $::env(LONGSLEW); lsl $lp $lim before; tsum ls_before
  set_interactive_constraint_modes [all_constraint_modes -active]; foreach p $lp { set_max_transition $lim [get_pins $p] }; set_interactive_constraint_modes {}
  setOptMode -setupTargetSlack [envd STS 0.02] -holdTargetSlack 0.01; optDesign -postCTS; optDesign -postCTS -hold
  set_interactive_constraint_modes [all_constraint_modes -active]; if {[catch {foreach p $lp { set q [get_pins -quiet $p]; if {[sizeof_collection $q]} {reset_max_transition $q} }} e]} {puts "V7 LONGSLEW reset failed $e"}; set_interactive_constraint_modes {}
  # full restore: the original SDC again, then the propagated clock (e30a90f0, CTS_SETTINGS.md)
  update_constraint_mode -name func_mode -sdc_files SCE_apr.sdc; set_interactive_constraint_modes [all_constraint_modes -active]
  catch {reset_clock_latency -source [get_ports i_clk] -clock [get_clocks i_clk]}; set_propagated_clock [all_clocks]; set_interactive_constraint_modes {}
  puts "V7 LONGSLEW restored SCE_apr.sdc period [lindex [get_property [get_clocks i_clk] period] 0] unc [lindex [get_property [get_clocks i_clk] setup_uncertainty] 0] propagated [get_property [get_clocks i_clk] is_propagated]"
  setOptMode -setupTargetSlack 0.0 -holdTargetSlack 0.0; set l2 {}; foreach p $lp { if {[sizeof_collection [get_pins -quiet $p]]} {lappend l2 $p} }; lsl $l2 $lim after; tsum ls_after; saveDesign DBS/longslew; puts "V7 LONGSLEW left in saved SDC: [exec sh -c {cat DBS/longslew.dat/mmmc/modes/func_mode/*.sdc | grep -c set_max_transition || true}]" }
