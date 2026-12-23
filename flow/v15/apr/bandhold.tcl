# bandhold.tcl (4d44f7ae, 15:1x): clock_opt_design switches hard fences off ("Hard fence disabled"). From CTS on: listed flops in the band FIXED, hard blockage over the whole band.
# on: before the clock pairs and CTS; off: before the fillers.
proc bandhold_on {} { set e 0; set W [lindex [lindex [dbGet top.fPlan.box] 0] 2]; foreach r [bandfence_edges] { lassign $r a b; set k 0; set o 0
    foreach p [dbQuery -area [list 0 [expr {$a+0.1}] $W [expr {$b-0.1}]] -objType inst] { set c [dbGet $p.cell.name]; if {[string match sram* $c]} continue
      if {[regexp {^M?DFF} $c]} {dbSet $p.pStatus fixed; incr k} else {incr o} }
    createPlaceBlockage -type hard -box 0 $a $W $b -name BANDHOLD_$e; puts "V7 BANDHOLD edge $e fixed flops $k others $o"; incr e }; flush stdout }
proc bandhold_off {} { for {set e 0} {$e < 4} {incr e} { catch {deletePlaceBlockage BANDHOLD_$e} }; set k 0; set W [lindex [lindex [dbGet top.fPlan.box] 0] 2]
  foreach r [bandfence_edges] { lassign $r a b; foreach p [dbQuery -area [list 0 [expr {$a+0.1}] $W [expr {$b-0.1}]] -objType inst] { if {[regexp {^M?DFF} [dbGet $p.cell.name]] && [dbGet $p.pStatus] eq "fixed"} {dbSet $p.pStatus placed; incr k} } }
  puts "V7 BANDHOLD off, flops released $k, blockages left [llength [dbGet -e top.fPlan.pBlkgs.name BANDHOLD_*]]" }
