# bandchk.tcl: check in the database that no supply shape of ours touches the SRAM ring in the band rows; sourced by band_pg.tcl and by finish.tcl
if {![info exists BAND]} {set BAND [envd BAND 0]}; set hd [expr {$BAND*3.69+0.45}]
proc bandstrap_off {} { set k 0; while {[llength [dbGet -e top.fPlan.pBlkgs.name BANDSTRAP_$k]]} {deletePlaceBlockage BANDSTRAP_$k; incr k}; puts "V7 BANDSTRAP $k blockages removed, left [llength [dbGet -e top.fPlan.pBlkgs]]" }
# band boxes: only the part under the SRAM (from 0.4 um inside the edge)
set bb {}; foreach m [dbGet -p2 top.insts.cell.name sram_1024x8_t13] { lassign [lindex [dbGet $m.box] 0] x0 y0 x1 y1; if {[dbGet $m.orient] eq "R0"} {lappend bb [list $y0 [expr {$y0+$hd}] 1]} else {lappend bb [list [expr {$y1-$hd}] $y1 0]} }; set bb [lsort -unique $bb]; set W [lindex [lindex [dbGet top.fPlan.box] 0] 2]
# vias of ours between METAL1 and METAL3 that sroute / addStripe made on band rails (stacks through the ring) are removed; METAL4 to METAL6 vias on the ring itself stay as before
proc bvias {} { set r {}; foreach n {VDD VSS} { foreach v [dbGet -e [dbGet -p top.nets.name $n].sVias] { set b [dbGet $v.via.botLayer.name]; if {$b ni {METAL1 METAL2}} continue; lassign [lindex [dbGet $v.pt] 0] x y
  foreach q $::bb { lassign $q u v2 up; if {$up ? ($y > $u+0.4 && $y < $v2) : ($y > $u && $y < $v2-0.4)} {lappend r [list $n $b $x $y]} } } }; return $r }
# BAND=4: the power stage also ties the rail at 14.76 um (VDD) to the SRAM's METAL4 side rings (64 METAL3-4 vias, some METAL4-5-6); taken off, so the ring supply is exactly that of v13
proc band_side_off {} { if {$::BAND != 4} return; foreach q $::bb { lassign $q u v up; set y [expr {$up ? $u+14.76 : $v-14.76}]
  foreach {lo hi} {METAL3 METAL4 METAL4 METAL5 METAL5 METAL6} {editPowerVia -nets VDD -delete_vias 1 -bottom_layer $lo -top_layer $hi -area [list -1 [expr {$y-0.4}] [expr {$::W+1}] [expr {$y+0.4}]]}
  # the tops of the same stacks at the die ring (x 5 from the left and right edge, METAL6-7-8): without the lower part they hang free (8 dangling reports in the B4 finish test)
  foreach {lo hi} {METAL6 METAL7 METAL7 METAL8} { foreach {xa xb} [list -1 9 [expr {$::W-9}] [expr {$::W+1}]] {editPowerVia -nets VDD -delete_vias 1 -bottom_layer $lo -top_layer $hi -area [list $xa [expr {$y-0.4}] $xb [expr {$y+0.4}]]} } }
  set k 0; foreach v [dbGet -e [dbGet -p top.nets.name VDD].sVias] { set y [lindex [lindex [dbGet $v.pt] 0] 1]; foreach q $::bb { lassign $q u w up; if {abs(($up ? $y-$u : $w-$y)-14.76) < 0.1 && [dbGet $v.via.botLayer.name] in {METAL3 METAL4 METAL5} || ([dbGet $v.via.botLayer.name] in {METAL6 METAL7} && abs(($up ? $y-$u : $w-$y)-14.76) < 0.1 && ([lindex [lindex [dbGet $v.pt] 0] 0] < 9 || [lindex [lindex [dbGet $v.pt] 0] 0] > $::W-9))} {incr k} } }
  puts "V7 BAND side ring vias left at 14.76 um: $k (0 wanted)" }
# contact check: nothing of ours on METAL3 and no METAL1-2-3 stack to METAL3 inside the band
proc bandchk {tag} { set v3 0; set v12 0; foreach x [bvias] {if {[lindex $x 1] eq "METAL2"} {incr v3} else {incr v12}}; set w3 0
  foreach n {VDD VSS} { foreach w [dbGet -e -p2 [dbGet -p top.nets.name $n].sWires.layer.name METAL3] { lassign [lindex [dbGet $w.box] 0] a b c d; foreach q $::bb { lassign $q u v up; if {$d > ($up ? $u+0.4 : $u) && $b < ($up ? $v : $v-0.4)} {incr w3} } } }
  puts "V7 BANDCHK $tag vias METAL2-3 in the band $v3 (0 wanted), own METAL3 supply wires $w3 (0 wanted), vias METAL1-2 $v12" }
