# ICV finds M1.S.3 (wide-metal spacing) under row rails that verify_drc cannot see. XY = "x,y x,y ..." (um, from ICV); for each spot swap the data cell
# there to another drive of the same function (same width first, then one that fits into free space), reroute, and leave the result as DBS/pr.
proc cw {m} { lindex [dbGet [dbGet -p head.libCells.name $m].size] 0 0 }
proc ialts {m} { if {[regexp {^(TLAT|CLK|INVX|FILL|ANT|sram)} $m] || ![regexp {^(.*X)(\d+|L)$} $m -> b z]} {return {}}; set r {}; set w0 [cw $m]
  foreach a [dbGet -e [dbGet -p head.libCells.name ${b}*].name] { if {$a ne $m && [regexp "^[string map {+ \\+} $b](\\d+|L)\$" $a]} {lappend r [list $a [expr {[cw $a]-$w0}]]} }
  lmap x [lsort -real -index 1 [lmap x $r {expr {[lindex $x 1] >= -0.001 ? $x : [continue]}}]] {lindex $x 0} }
proc ifits {i m} { set ip [dbGet -p top.insts.name $i]; lassign [lindex [dbGet $ip.box] 0] x0 y0 x1 y1; set nx [expr {$x0+[cw $m]}]; if {$nx <= $x1+1e-6} {return 1}
  foreach o [dbQuery -areas [list [expr {$x1+0.001}] [expr {$y0+0.01}] [expr {$nx-0.001}] [expr {$y1-0.01}]] -objType inst] {return 0}
  foreach r [dbGet top.fPlan.rows.box] { lassign $r a b c d; if {abs($b-$y0)<0.01 && $nx <= $c+1e-6} {return 1} }; return 0 }
setEcoMode -batchMode false -LEQCheck false -honorDontTouch false -honorDontUse false -honorFixedStatus false -refinePlace false -updateTiming true
set idone {}
foreach xy $::env(XY) { lassign [split $xy ,] x y; set hit 0
  foreach o [dbQuery -areas [list [expr {$x-0.3}] [expr {$y-0.3}] [expr {$x+0.3}] [expr {$y+0.3}]] -objType inst] { set i [dbGet $o.name]; set m [dbGet $o.cell.name]
    if {$i in $idone} {set hit 1; break}
    foreach a [ialts $m] { if {![ifits $i $a]} continue; ecoChangeCell -inst $i -cell $a; lappend idone $i; set hit 1; puts "V7 ICVFIX $xy $i $m -> $a"; break }
    if {$hit} break
    # nothing of the same size or larger fits: next smaller drives, if the cell has slack to spare (raw slack of the design's worst path + 0.04)
    if {[regexp {^(TLAT|CLK|INVX|FILL|ANT|sram|.*DFF)} $m] || ![regexp {^(.*X)(\d+|L)$} $m -> b z]} continue
    set s0 [sl -late]; set sc [sl -late -through [get_pins $i/Y]]; puts "V7 ICVFIX $xy $i $m slack $sc worst $s0"; if {$sc < $s0+0.04} continue
    set c {}; foreach a [dbGet -e [dbGet -p head.libCells.name ${b}*].name] { if {[regexp "^[string map {+ \\+} $b](\\d+)\$" $a] && [cw $a] < [cw $m]-0.001} {lappend c [list $a [cw $a]]} }
    foreach x [lsort -real -decreasing -index 1 $c] { set a [lindex $x 0]; ecoChangeCell -inst $i -cell $a; lappend idone $i; set hit 1; puts "V7 ICVFIX $xy $i $m -> $a (smaller)"; break }
    if {$hit} break }
  if {!$hit} {puts "V7 ICVFIX $xy no swap fits: [dbGet [dbQuery -areas [list [expr {$x-0.3}] [expr {$y-0.3}] [expr {$x+0.3}] [expr {$y+0.3}]] -objType inst].cell.name]"} }
setEcoMode -reset
ecoRoute; extractRC; puts "V7 ICVFIX drc [ndrc]"; tsum icvfix
saveDesign DBS/pr
saveNetlist out/st_pr.v -excludeLeafCell
