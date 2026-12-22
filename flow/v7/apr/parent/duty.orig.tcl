# SRAM CLK low-pulse correction right after CTS (v6 method: CLKINV has a slower fall, INV a slower rise; swapping one of them on the SRAM clock
# path moves the falling edge against the rising edge). Tree only: source clock and SDC stay as they are. Tried widest-shared stage first,
# a swap is kept when the summed shortfall to DTGT shrinks and setup / output slack stay inside the guards; post-CTS optimisation follows.
# env: DTGT (0.915, 0 = off)  DTIME seconds (900)  DR2R (0.02)  DTBO (0.10)
set dtgt [envd DTGT 0.915]
proc d_sync {} { report_timing -late -to $::sin -max_paths 1 -collection }
proc d_lows {} { d_sync; set op [lindex [get_property [get_clocks i_clk] period] 0]; set r {}
  foreach s $::srams { set c [get_pins $s/CLK]; lappend r [expr {$::P/2.0+$op/2.0+[get_property $c arrival_max_rise]-[get_property $c arrival_max_fall]}] }; return $r }
proc d_score {l} { set s 0.0; foreach x $l {set s [expr {$s+min($x,$::dtgt)}]}; return $s }
proc d_min {l} { lindex [lsort -real $l] 0 }
proc d_alts {m} { if {![regexp {^(CLK)?INVX(\d+)$} $m -> f z]} {return {}}; set S {4 6 8 12 16 20}; set k [lsearch $S $z]; set r {}
  set o [expr {$f eq "CLK" ? "INVX" : "CLKINVX"}]; lappend r $o$z
  foreach j [list [expr {$k+1}] [expr {$k-1}]] { if {$k >= 0 && $j >= 0 && $j < [llength $S]} {lappend r $o[lindex $S $j]} }; return $r }
if {$dtgt > 0} {
  array set nsr {}
  foreach s $::srams { set pin [get_pins $s/CLK]
    for {set k 0} {$k < 60} {incr k} { set d [get_pins -quiet -of_objects [get_nets -of_objects $pin] -filter "direction==out"]; if {[sizeof_collection $d] != 1} break
      set c [get_cells -of_objects $d]; set cn [get_object_name $c]; if {![regexp {INVX} [get_property $c ref_lib_cell_name]]} break
      if {[info exists nsr($cn)]} {incr nsr($cn)} else {set nsr($cn) 1}
      set pin [get_pins -of_objects $c -filter "direction==in"] } }
  set cand {}; foreach n [array names nsr] {lappend cand [list $n $nsr($n)]}; set cand [lsort -integer -decreasing -index 1 $cand]
  set l [d_lows]; set sc [d_score $l]; set r0 [wns]; set t0 [sl -late -to [all_outputs]]; set c0 [clock seconds]
  puts [format "V7 DUTY start low %.3f mean %.3f candidates %d setup %+.3f out %+.3f" [d_min $l] [expr ([join $l +])/[llength $l].0] [llength $cand] $r0 $t0]; flush stdout
  setEcoMode -batchMode false -LEQCheck false -honorDontTouch false -honorDontUse false -honorFixedStatus false -refinePlace false -updateTiming true
  set goal [expr {[llength $::srams]*$dtgt}]; set nk 0
  for {set pass 0} {$pass < 2 && $sc < $goal-0.002} {incr pass} { foreach x $cand { lassign $x cn ns
    if {$sc >= $goal-0.002 || [clock seconds]-$c0 > [envd DTIME 900]} break
    set m [get_property [get_cells $cn] ref_lib_cell_name]; set bs $sc; set ba ""
    foreach a [d_alts $m] { if {[catch {ecoChangeCell -inst $cn -cell $a} e]} {puts "V7 DUTY $cn $a $e"; continue}
      set s1 [d_score [d_lows]]; if {$s1 > $bs+0.002*$ns} { set w [wns]; set t [sl -late -to [all_outputs]]
        if {$w >= $r0-[envd DR2R 0.02] && $t >= $t0-[envd DTBO 0.10]} {set bs $s1; set ba $a} }
      if {$pass == 0 && $ba ne ""} break }
    set cur [get_property [get_cells $cn] ref_lib_cell_name]
    if {$ba eq ""} { if {$cur ne $m} {ecoChangeCell -inst $cn -cell $m} } else { if {$cur ne $ba} {ecoChangeCell -inst $cn -cell $ba}
      set sc $bs; incr nk; puts [format "V7 DUTY swap %s %s->%s srams %d low %.3f setup %+.3f out %+.3f" $cn $m $ba $ns [d_min [d_lows]] [wns] [sl -late -to [all_outputs]]]; flush stdout } } }
  setEcoMode -reset
  refinePlace; set l [d_lows]
  puts [format "V7 DUTY end low %.3f mean %.3f swaps %d setup %+.3f out %+.3f sec %d" [d_min $l] [expr ([join $l +])/[llength $l].0] $nk [wns] [sl -late -to [all_outputs]] [expr {[clock seconds]-$c0}]]
}
