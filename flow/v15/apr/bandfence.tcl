# bandfence.tcl: only listed flops in the rows under the SRAM rings (BAND=2 or 4). One fence per pin edge; a fence keeps every other cell out in placement, CTS and optimisation.
# source after the power stage, before placement:  source bandfence.tcl; bandfence_on      check after every stage: bandfence_count TAG
# list: file BANDFLOPS (default bandflops.txt), lines "edge instance", edge 0..3 = pin edges from the bottom. Set BANDDENS=1 (no partial blockage in the band).
proc bandfence_edges {} { set bd [expr {$::env(BAND)*3.69}]; set o {}
  foreach p [dbGet -p2 top.insts.cell.name sram_1024x8_t13] { lassign [lindex [dbGet $p.box] 0] x0 y0 x1 y1
    if {[dbGet $p.orient] eq "R0"} {lappend o [list [format %.3f $y0] [format %.3f [expr {$y0+$bd}]]]} else {lappend o [list [format %.3f [expr {$y1-$bd}]] [format %.3f $y1]]} }
  return [lsort -real -index 0 [lsort -unique $o]] }
proc bandfence_on {} { set f [open [expr {[info exists ::env(BANDFLOPS)] ? $::env(BANDFLOPS) : "bandflops.txt"}]]; array set g {0 {} 1 {} 2 {} 3 {}}; set miss 0
  foreach l [split [string trim [read $f]] "\n"] { lassign $l e n; if {[dbGet -e top.insts.name $n] eq ""} {incr miss} else {lappend g($e) $n} }; close $f
  set ed [bandfence_edges]; if {[llength $ed] != 4} {error "band edges: $ed"}
  set W [lindex [lindex [dbGet top.fPlan.box] 0] 2]
  for {set e 0} {$e < 4} {incr e} { lassign [lindex $ed $e] a b; createInstGroup BAND_$e -fence 0 $a $W $b; addInstToInstGroup BAND_$e $g($e)
    set w 0; foreach n $g($e) {set w [expr {$w+[dbGet [dbGet -p top.insts.name $n].cell.size_x]}]}
    puts [format "V7 BANDFENCE edge %d y %s..%s flops %d fill %.3f" $e $a $b [llength $g($e)] [expr {$w/($W*$::env(BAND))}]] }
  puts "V7 BANDFENCE names not found: $miss" }
proc bandfence_count {tag} { set e 0; foreach r [bandfence_edges] { lassign $r a b; set ff 0; set ot 0; set wd 0.0; array unset k
    foreach p [dbQuery -area [list 0 [expr {$a+0.1}] [lindex [lindex [dbGet top.fPlan.box] 0] 2] [expr {$b-0.1}]] -objType inst] { set c [dbGet $p.cell.name]; if {[string match sram* $c] || [string match FILL* $c]} continue
      set wd [expr {$wd+[dbGet $p.cell.size_x]}]; if {[regexp {^M?DFF} $c]} {incr ff} else {incr ot; incr k($c)} }
    puts [format "V7 BANDCOUNT %s edge %d flops %d others %d fill %.3f %s" $tag $e $ff $ot [expr {$wd/([lindex [lindex [dbGet top.fPlan.box] 0] 2]*$::env(BAND))}] [array get k]]; incr e }; flush stdout }
# main 15:1x: after CTS, ctsopt and routing the band holds only flops, clock pairs, pin repeaters (PINREP_*) and antenna diodes, and every planned band flop is still in its edge; otherwise stop (database is saved before)
catch {rename bandfence_count0 {}}; rename bandfence_count bandfence_count0
proc bandfence_count {tag} { bandfence_count0 $tag; if {![file exists bandhold.tcl]} return
  set f [open [expr {[info exists ::env(BANDFLOPS)] ? $::env(BANDFLOPS) : "bandflops.txt"}]]; array set pl {}; foreach l [split [string trim [read $f]] "\n"] { lassign $l e n; set pl($n) $e }; close $f
  set W [lindex [lindex [dbGet top.fPlan.box] 0] 2]; set e 0; set bad {}; array set in {}
  foreach r [bandfence_edges] { lassign $r a b; foreach p [dbQuery -area [list 0 [expr {$a+0.1}] $W [expr {$b-0.1}]] -objType inst] { set c [dbGet $p.cell.name]; set n [dbGet $p.name]
      if {[string match sram* $c] || [string match FILL* $c] || [string match ANTENNA* $c] || [string match V7_PAIR_* $n] || [string match PINREP_* $n]} continue
      if {[regexp {^(M?DFF|EDFF)} $c]} {set in($n) $e} else {lappend bad "$n/$c"} }; incr e }
  set left {}; set np 0; foreach n [array names pl] { if {[info exists in($n)] && $in($n) == $pl($n)} {incr np; continue}; if {[dbGet -e top.insts.name $n] ne ""} {lappend left $n} }
  puts "V7 BANDPROOF $tag planned flops in place $np of [array size pl], left [llength $left], foreign cells [llength $bad]"
  if {$tag in {cts ctsopt route} && ([llength $left] || [llength $bad])} { puts "V7 STOP band $tag left: [lrange $left 0 9] foreign: [lrange $bad 0 9]"; flush stdout; exit }; flush stdout }
