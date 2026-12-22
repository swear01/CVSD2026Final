# few launch flops with a late clock: move their CK pin to a nearby leaf net that switches earlier (same gating cells above, no SRAM / ICG sinks, no useful-skew driver).
# RETAP = "flop:min:max ..." wanted advance in ns. Own setup and hold (at P) limit the advance. Then ecoRoute; result is DBS/pr. TA rules: a normal clock-tree ECO, SDC untouched.
proc ckarr {i} { get_property [get_pins $i/CK] arrival_max_rise }
proc cknet {i} { set n [get_nets -quiet -of_objects [get_pins $i/CK]]; get_object_name [index_collection $n 0] }
proc drvpin {n} { get_pins -quiet -of_objects [get_nets $n] -filter "direction==out && is_hierarchical==false" }
proc drv {n} { set d [drvpin $n]; expr {[sizeof_collection $d] ? [get_object_name [get_cells -of_objects $d]] : "PORT"} }
# clock gates above a flop, walked on the flat database; the walk must end at port i_clk, otherwise the flop is not touched
proc gates {i} { set ip [dbGet -p top.insts.name $i]; set r {}
  for {set k 0} {$k < 80} {incr k} { set m [dbGet $ip.cell.name]; set in {CK A}; set net 0x0
    foreach t [dbGet $ip.instTerms] { if {[dbGet $t.cellTerm.name] in $in} {set net [dbGet $t.net]; break} }
    if {$net in {0x0 ""}} {return "LOST $i"}; if {[dbGet $net.name] eq "i_clk"} {return "i_clk $r"}
    set d 0x0; foreach t [dbGet $net.instTerms] { if {[dbGet $t.isOutput]} {set d [dbGet $t.inst]; break} }; if {$d eq "0x0"} {return "LOST [dbGet $net.name]"}
    set ip $d; if {[string match TLAT* [dbGet $ip.cell.name]]} {lappend r [dbGet $ip.name]} }; return "LOST deep" }
set gk [expr {$::P-[lindex [get_property [get_clocks i_clk] period] 0]+0.1-$::padj}]
puts "V7 SPOT start P $::P gk $gk guide [expr {[wns]+$gk}] hold [hwns]"
set done 0; set bx [envd BOX 70]
foreach e $::env(RETAP) { lassign [split $e :] f mn mx; set ip [dbGet -e -p top.insts.name $f]; if {$ip eq ""} {puts "V7 SPOT $f not found"; continue}
  set n0 [cknet $f]; set a0 [ckarr $f]; set g0 [gates $f]; set ds [expr {[sl -late -to $f/D]+$gk}]; set qs [expr {[sl -late -from $f/CK]+$gk}]; set hq [sl -early -from $f/CK]
  lassign [lindex [dbGet $ip.pt] 0] x y; puts [format "V7 SPOT %s net %s drv %s arr %.3f gates %s setup-in %+.3f setup-out %+.3f hold-out %+.3f" $f $n0 [drv $n0] $a0 $g0 $ds $qs $hq]
  set best {}; array unset seen
  foreach o [dbQuery -areas [list [expr {$x-$bx}] [expr {$y-$bx}] [expr {$x+$bx}] [expr {$y+$bx}]] -objType inst] { if {![string match *DFF* [dbGet $o.cell.name]]} continue
    set i [dbGet $o.name]; set n [cknet $i]; if {$n eq $n0 || $n eq "0x0"} continue; lassign [lindex [dbGet $o.pt] 0] u v; set d [expr {abs($u-$x)+abs($v-$y)}]
    if {[info exists seen($n)] && [lindex $seen($n) 0] <= $d} continue; set seen($n) [list $d $i] }
  foreach n [array names seen] { lassign $seen($n) d i; set adv [expr {$a0-[ckarr $i]}]; if {$adv < $mn || $adv > $mx} continue
    set cells {}; foreach_in_collection q [get_cells -quiet -of_objects [get_pins -quiet -of_objects [get_nets $n] -filter "is_hierarchical==false"]] {lappend cells [get_property $q ref_lib_cell_name]}; set dr [drv $n]; set why ok
    if {[lsearch -glob $cells sram*] >= 0 || [lsearch -glob $cells TLAT*] >= 0} {set why sram/icg}
    if {[string match *USK* $dr]} {set why useful-skew}; if {[gates $i] ne $g0 || ![string match "i_clk*" $g0]} {set why gating}
    if {$why eq "ok" && $adv > $ds-0.012} {set why own-setup}; if {$why eq "ok" && $adv > $hq-0.010} {set why hold}
    puts [format "V7 SPOT   cand %s drv %s adv %.3f dist %.1f fanout %d %s" $n $dr $adv $d [llength $cells] $why]
    if {$why eq "ok"} {lappend best [list $d $n $adv]} }
  if {![llength $best]} {puts "V7 SPOT $f no candidate"; continue}
  lassign [lindex [lsort -real -index 0 $best] 0] d n adv
  detachTerm $f CK; attachTerm $f CK $n; incr done; if {[gates $f] ne $g0} {puts "V7 SPOT FATAL $f gating changed: $g0 -> [gates $f]"; exit 5}; puts "V7 SPOT MOVED $f $n0 -> [cknet $f] adv $adv dist $d gates $g0" }
puts "V7 SPOT moved $done"
setNanoRouteMode -routeWithTimingDriven false -routeWithSiDriven true -routeInsertAntennaDiode true -routeAntennaCellName ANTENNA -drouteFixAntenna true
ecoRoute; extractRC; set d [ndrc]; if {$d > 0} {ecoRoute -fix_drc; extractRC; set d [ndrc]}
puts "V7 SPOT drc $d guide [expr {[wns]+$gk}] hold [hwns]"; tsum spot; worst spot 400
saveDesign DBS/pr
saveNetlist out/st_pr.v -excludeLeafCell
