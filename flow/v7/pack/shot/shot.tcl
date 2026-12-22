set L [open box.txt w]
source 04_APR/final
puts $L "die [dbGet top.fPlan.box]"
set srams [dbGet -p2 top.insts.cell.name sram*]
foreach i $srams { puts $L "sram [dbGet $i.name] [dbGet $i.box]" }
set x0 1e9; set y0 1e9; set x1 -1e9; set y1 -1e9
foreach r [dbGet $srams.box] { foreach {a c d e} $r break; if {$a<$x0} {set x0 $a}; if {$c<$y0} {set y0 $c}; if {$d>$x1} {set x1 $d}; if {$e>$y1} {set y1 $e} }
puts $L "srambbox $x0 $y0 $x1 $y1"
fit
catch {gui_dump_picture full_chip.png -format PNG -width 2420 -height 1600} m; puts $L "full $m"
# placement-only view (routing hidden)
catch {setLayerPreference net -isVisible 0} m; puts $L "hide net: $m"
catch {setLayerPreference power -isVisible 0} m; puts $L "hide power: $m"
catch {setLayerPreference pwrdm -isVisible 0} m
fit
catch {gui_dump_picture full_chip_placement.png -format PNG -width 2420 -height 1600} m; puts $L "place $m"
catch {setLayerPreference net -isVisible 1} m
catch {setLayerPreference power -isVisible 1} m
# SRAM zoom: lower-left corner of the SRAM array, ~2 macros wide, 1 row + core edge
set w [expr {($x1-$x0)/3.5}]
zoomBox [expr {$x0-10}] [expr {$y0-10}] [expr {$x0+$w}] [expr {$y0+$w/1.5}]
catch {gui_dump_picture sram_zoom.png -format PNG -width 2400 -height 1600} m; puts $L "zoom $m"
puts $L "zoombox [expr {$x0-10}] [expr {$y0-10}] [expr {$x0+$w}] [expr {$y0+$w/1.5}]"
close $L
exit
