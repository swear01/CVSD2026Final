# band_pg.tcl: power of the rows under the SRAM rings (BAND=2 or 4), sourced after the power stage of apr_v7.tcl.
# From the pin edge into the SRAM there is first a VDD ring, then a VSS ring (places left out). Rails: VDD 0, VSS 3.69, VDD 7.38, VSS 11.07, VDD 14.76; outside (normal rows): VSS -3.69, VDD -7.38.
# VDD straps start at the VDD rail 7.38 um outside (21 full stacks to METAL6), not at the edge rail (depth 0), whose vias to METAL6 share METAL3 with the SRAM ring as in v12 / v13.
# Default (rules e30a90f0, RULING_band.md (d)): band rails are fed only by METAL2 straps from the rails of the first normal rows, no contact of ours with the ring in the band. BANDRING=1: also vias strap -> ring (not for submission).
# BANDX = local x of the strap pairs, between the pin groups and off the zone of the clock pair; moved in steps of 0.46, at most 6.9 um (METAL6 sets at distance 60 need more than 2.8), when a METAL6 stripe is near. A WARN 'no free place' means a VDD-VSS short: never go on with it. Check: BANDCHK lines; strap list out/band_straps.txt
set bw [envd BANDW 0.6]; set bx [envd BANDX {22 64 109 185.5 221 265}]; set ring [envd BANDRING 0]; set bars {}; set pbl {}; set hd [expr {$BAND*3.69+0.45}]
set m6 {}; foreach n {VDD VSS} { foreach w [dbGet -e -p2 [dbGet -p top.nets.name $n].sWires.layer.name METAL6] { lassign [lindex [dbGet $w.box] 0] a b c d; if {$d-$b > 50} {lappend m6 [list $a $c]} } }; set m6 [lsort -unique $m6]
proc bfree {x} { foreach q $::m6 { lassign $q a c; if {$x+1.2 > $a && $x-1.2 < $c} {return 0} }; return 1 }
source bandchk.tcl
puts "V7 BAND vias METAL1-2-3 on band rails before: [llength [bvias]]"
foreach q $bb { lassign $q u v up; if {$up} {set ar [list -1 [expr {$u+0.4}] [expr {$W+1}] $v]} else {set ar [list -1 $u [expr {$W+1}] [expr {$v-0.4}]]}
  foreach {lo hi} {METAL1 METAL2 METAL2 METAL3} { if {[catch {editPowerVia -delete_vias 1 -bottom_layer $lo -top_layer $hi -area $ar} e]} {puts "V7 BAND delete $lo: $e"} } }
puts "V7 BAND vias METAL1-2-3 on band rails after removal: [llength [bvias]]"
band_side_off
proc bst {net x a b w} { foreach {o v} [list -nets $net -shape STRIPE -layer_vertical METAL2 -layer_horizontal METAL2 -width_vertical $w -width_horizontal $w -create_crossover_vias 0 -snap 0 -use_wire_group 0 -drc_on 0] { if {[catch {setEditMode $o $v} e] && ![info exists ::bsw($o)]} {set ::bsw($o) 1; puts "V7 BAND option $o not used"} }; editAddRoute $x $a; editCommitRoute $x $b }
foreach m [dbGet -p2 top.insts.cell.name sram_1024x8_t13] { lassign [lindex [dbGet $m.box] 0] x0 y0 x1 y1; set r0 [expr {[dbGet $m.orient] eq "R0"}]; set nm [lindex [dbGet $m.name] 0]
  foreach lx $bx { set k 0; set xc [expr {$x0+$lx}]; while {![bfree $xc] && $k < 30} {incr k; set xc [expr {$x0+$lx+($k%2 ? 1 : -1)*0.46*(($k+1)/2)}]}; if {![bfree $xc]} {puts "V7 BAND WARN no free place near $nm $lx"}
    foreach {net dx a b} [list VDD -0.45 -7.63 [expr {$BAND*3.69+0.25}] VSS 0.45 -3.94 [expr {$BAND == 4 ? 11.32 : ($ring ? 11.0 : 3.94)}]] {
      if {$r0} {set u [expr {$y0+$a}]; set v [expr {$y0+$b}]} else {set u [expr {$y1-$b}]; set v [expr {$y1-$a}]}
      set x [expr {round(($xc+$dx)*200)/200.0}]; bst $net $x $u $v $bw; lappend bars [list $net $x $u $v $nm]; lappend pbl [list [expr {floor(($x-$bw/2-0.2)/0.46+1e-6)*0.46}] $u [expr {ceil(($x+$bw/2+0.2)/0.46-1e-6)*0.46}] $v] } } }
# blockage edges go outward to the 0.46 um site grid: Innovus drops a site that is only partly covered (trial 14:42: 2 METAL2 shorts, cells 0.03 um beside a strap)
# no cell under a strap (trial 14:32: 9 METAL2 spacing faults, flop pins beside a strap): hard blockage on the strap columns, rows only; fillers go in later (bandstrap_off in finish.tcl)
proc bandstrap_on {} { set k 0; foreach q $::pbl { lassign $q a b c d; createPlaceBlockage -type hard -box $a [expr {$b+0.3}] $c [expr {$d-0.3}] -name BANDSTRAP_$k; incr k }; puts "V7 BANDSTRAP $k placement blockages" }
bandstrap_on
file mkdir out; set f [open out/band_straps.txt w]; puts $f "# net x_center y_low y_high SRAM   METAL2, width $bw um, status special route"
foreach b $bars { lassign $b net x u v nm; puts $f [format "%s %.3f %.3f %.3f %s" $net $x $u $v $nm]; set ar [list [expr {$x-$bw/2}] $u [expr {$x+$bw/2}] $v]
  editPowerVia -nets $net -add_vias 1 -bottom_layer METAL1 -top_layer METAL2 -area $ar -orthogonal_only 0
  if {$ring} {editPowerVia -nets $net -add_vias 1 -bottom_layer METAL2 -top_layer METAL3 -area $ar -skip_via_on_pin {} -orthogonal_only 0} }
close $f
# METAL3-4-5 via piles centred on the edge rail (depth 0): 4 dead ends without METAL5-6 at x 533.25 appear with 3 um METAL6 stripes and break ICV VIA3.S.2 / VIA4.S.2 (12 + 12, 15:22; Innovus DRC does not see them). None exist with 2 um stripes.
proc edge_piles {} { set r {}; foreach v [dbGet -e [dbGet -p top.nets.name VDD].sVias] { set L [dbGet $v.via.botLayer.name]; if {$L ni {METAL3 METAL4}} continue; lassign [lindex [dbGet $v.pt] 0] x y; foreach q $::bb { lassign $q u w up; if {abs($y-($up ? $u : $w)) < 0.05} {lappend r [list $L $x $y]; break} } }; return $r }
set ep [edge_piles]; set nv0 [llength [dbGet -e [dbGet -p top.nets.name VDD].sVias]]
foreach epv $ep { lassign $epv epl epx epy; editPowerVia -nets VDD -delete_vias 1 -bottom_layer $epl -top_layer [expr {$epl eq "METAL3" ? "METAL4" : "METAL5"}] -area [list [expr {$epx-1.2}] [expr {$epy-0.45}] [expr {$epx+1.2}] [expr {$epy+0.45}]] }
puts "V7 BAND via piles on the edge rail: [llength $ep] found, [llength [edge_piles]] left, VDD vias removed in total [expr {$nv0-[llength [dbGet -e [dbGet -p top.nets.name VDD].sVias]]}]: $ep"
bandchk power
# longest piece of band rail without a feed: distance between neighbouring straps of one net at one edge, and to the die edges
array unset L; foreach b $bars { lassign $b net x u v nm; lappend L($net,[format %.0f $u]) $x }; set mx 0; foreach k [array names L] { set p 0; foreach x [concat [lsort -real $L($k)] $W] { if {$x-$p > $mx} {set mx [expr {$x-$p}]}; set p $x } }
puts [format "V7 BAND %d: %d METAL2 straps, width %.2f, longest rail piece between straps %.1f um, ring vias %s" $BAND [llength $bars] $bw $mx [expr {$ring ? "ON (variant)" : "off"}]]
