# pinroom.tcl: keep room for late repairs at the SRAM Q / address pins. Source after the power stage, before place_design / place_opt_design.
# Partial blockage (maximum density, no row lost) on the 4 rows next to every SRAM edge; the zone of the clock pair at CLK stays clear.
# PINROOM = maximum density in % (0 = off); PINROOM_HOT = the same for the SRAMs in PINROOM_HOTLIST. Take off before the post-route repair: pinroom_off
proc pinroom_on {} { set d [expr {[info exists ::env(PINROOM)] ? $::env(PINROOM) : 85}]; set dh [expr {[info exists ::env(PINROOM_HOT)] ? $::env(PINROOM_HOT) : 75}]
  set hot [expr {[info exists ::env(PINROOM_HOTLIST)] ? $::env(PINROOM_HOTLIST) : {IMG_11__u_img IMG_19__u_img}}]; if {$d == 0} return; set k 0; set h [expr {4*3.69}]
  # with band rows (BAND=2 or 4) the blockage lies on the band rows only, density BANDDENS (0.70 = 70 %); 1 = none
  set bd [expr {[info exists ::env(BAND)] ? $::env(BAND)*3.69 : 0}]; if {$bd > 0} { set d [expr {round(100*([info exists ::env(BANDDENS)] ? $::env(BANDDENS) : 0.70))}]; set dh $d; if {$d >= 100} {set d [envd PINROOM 85]; set dh [envd PINROOM_HOT 75]; set bd 0; puts "V7 PINROOM on the first normal rows, none in the band"} }
  foreach p [dbGet -p2 top.insts.cell.name sram_1024x8_t13] { set n [lindex [dbGet $p.name] 0]; lassign [lindex [dbGet $p.box] 0] x0 y0 x1 y1
    if {[dbGet $p.orient] eq "R0"} {set a [expr {$y0-$h}]; set b $y0} else {set a $y1; set b [expr {$y1+$h}]}
    if {$bd > 0} { if {[dbGet $p.orient] eq "R0"} {set a $y0; set b [expr {$y0+$bd}]} else {set a [expr {$y1-$bd}]; set b $y1} }
    foreach {u v} {20 165 182 267} { createPlaceBlockage -type partial -density [expr {$n in $hot ? $dh : $d}] -box [expr {$x0+$u}] $a [expr {$x0+$v}] $b -name PINROOM_$k; incr k } }
  puts "V7 PINROOM $k partial blockages, density $d, hot $dh on [llength $hot] SRAMs" }
proc pinroom_off {} { set k 0; while {![catch {deletePlaceBlockage PINROOM_$k}] && $k < 63} {incr k}; puts "V7 PINROOM off, left [llength [dbGet -e top.fPlan.pBlkgs]]" }
