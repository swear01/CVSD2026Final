# longnet.tcl (after ctsopt, before "stage route"; knob LONGNET=1; code of 6f106ae6, hook_72q.tcl md5 61d3bbda, ran in gu_t72b and gu_t72c; its QN part is left out, qnfix.tcl does that): nets to SRAM address / data pins that are longer than LNLEN um or have a transition above LNSLEW
proc qnets {} { set r {}; foreach s $::srams { foreach t [dbGet [dbGet -p top.insts.name $s].instTerms] { if {[dbGet $t.isOutput] && [dbGet $t.net] ne "0x0"} {lappend r $t} } }; return $r }
# count: wire span (half perimeter) per Q net, the longest ones; delay CLK > Q from the arrival times
proc qcount {tag} { if {[catch { report_timing -late -to $::sin -max_paths 1 -collection; set l {}; foreach t [qnets] { set p [lindex [dbGet $t.name] 0]; set s [lindex [dbGet $t.inst.name] 0]; set a [get_property [get_pins $s/CLK] arrival_max_rise]; set d 0; foreach e {rise fall} { set v [get_property [get_pins $p] arrival_max_$e]; if {[string is double -strict $v] && $v-$a > $d} {set d [expr {$v-$a}]} }
      lassign [lindex [dbGet $t.net.box] 0] x0 y0 x1 y1; lappend l [list $d $p [expr {$x1-$x0+$y1-$y0}] [dbGet $t.net.numInputTerms]] }
    set l [lsort -real -decreasing -index 0 $l]; set n 0; foreach e $l {if {[lindex $e 0] > $::P-0.010} {incr n}}; puts [format "V7 SRAMQ %s max %.3f above %.3f: %d; longest delays %s" $tag [lindex $l 0 0] [expr {$::P-0.010}] $n [lmap e [lrange $l 0 9] {format "%s %.3f span %.0f loads %d;" [lindex $e 1] [lindex $e 0] [lindex $e 2] [lindex $e 3]}]] } e]} {puts "V7 SRAMQ $tag failed: $e"}; flush stdout }
# at the pin, get strong repeaters: BUFX20 near the driver, or an INVX20 pair (near the driver, halfway) when the pins are more than 700 um away. Data nets only. A repeater that does not help its own pins is removed again.
stage longnet; qcount before_longnet
report_timing -late -to $::sin -max_paths 1 -collection; tsum ln_before
set lnk [expr {$::P-[lindex [get_property [get_clocks i_clk] period] 0]+0.1-$::padj}]
proc ln_fail {f} { set h [open $f w]; foreach_in_collection p [report_timing -collection -late -to [all_registers] -max_paths 5000 -max_slack 0.10] { puts $h [format "%.3f\t%s\t%s" [expr {[get_property $p slack]+$::lnk}] [get_object_name [get_property $p launching_point]] [get_object_name [get_property $p capturing_point]]] }; close $h }
ln_fail out/ln_before.tsv
proc ln_row {x y} { set b ""; foreach r [dbGet top.fPlan.rows.box] { lassign $r a c d e; set xx [expr {min(max($x,$a+5),$d-20)}]; set q [expr {abs(($c+$e)/2.0-$y)+abs($xx-$x)}]; if {$b eq "" || $q < [lindex $b 0]} {set b [list $q $xx $c]} }; return [lrange $b 1 2] }
array unset LN; foreach s $::srams { foreach t [dbGet [dbGet -p top.insts.name $s].instTerms] { set n [lindex [dbGet $t.name] 0]; if {[regexp {/(A|D)\[[0-9]+\]$} $n]} { lappend LN([dbGet $t.net]) $n } } }
set lnl {}; set lnn 0; set lnr {}
foreach np [array names LN] { if {$np eq "0x0" || [dbGet $np.isClock]} continue; incr lnn; set dt ""; foreach t [dbGet $np.instTerms] { if {[dbGet $t.isOutput]} {set dt $t} }; if {$dt eq ""} continue
  lassign [lindex [dbGet $np.box] 0] x0 y0 x1 y1; set len [expr {$x1-$x0+$y1-$y0}]; set sw 0; foreach p $LN($np) { set v [get_property [get_pins $p] slew_max_rise]; if {[string is double -strict $v] && $v > $sw} {set sw $v} }
  if {$len < [envd LNLEN 1200] && $sw < [envd LNSLEW 0.5]} continue
  lappend lnl [list [sl -late -to [get_pins $LN($np)]] $len $sw [dbGet $dt.inst.cell.name] [lindex [dbGet $dt.name] 0] $LN($np) [lindex [dbGet $dt.pt] 0]] }
puts "V7 LONGNET nets to SRAM A / D pins $lnn, over the limits [llength $lnl]"; set lnd 0; setEcoMode -reset; setEcoMode -honorDontTouch true -updateTiming false -refinePlace false
foreach e [lsort -real -index 0 $lnl] { lassign $e s len sw c d pins pt; set sx 0; set sy 0; foreach p $pins { lassign [lindex [dbGet [dbGet -p top.insts.instTerms.name $p].pt] 0] a b; set sx [expr {$sx+$a}]; set sy [expr {$sy+$b}] }
  set sx [expr {$sx/double([llength $pins])}]; set sy [expr {$sy/double([llength $pins])}]; lassign $pt dx dy; set dist [expr {abs($sx-$dx)+abs($sy-$dy)}]; set ff [regexp {DFF} $c]; set doit [expr {$lnd < [envd LNMAX 40] && $s+$::lnk < [envd LNSLACK 0.30] && $s+$::lnk >= [envd LNMIN -99] && ($ff || [envd LNBUF 0])}]
  puts [format "V7 LONGNET %s %s len %.0f slew %.3f slack %+.3f pins %d dist %.0f %s: %s" $d $c $len $sw [expr {$s+$::lnk}] [llength $pins] $dist [expr {$doit ? "repeat" : "keep"}] $pins]; if {!$doit} continue
  set l1 [ln_row [expr {$dx+3}] $dy]; if {$dist > 700} { set l2 [ln_row [expr {($dx+$sx)/2}] [expr {($dy+$sy)/2}]]; set r [catch {ecoAddRepeater -term [join $pins { }] -cell {INVX20 INVX20} -loc [concat $l1 $l2] -name [list V7_LN_${lnd}_A V7_LN_${lnd}_B]} m] } else { set r [catch {ecoAddRepeater -term [join $pins { }] -cell BUFX20 -loc $l1 -name V7_LN_${lnd}_A} m] }
  if {$r} {puts "V7 LONGNET $d not done: $m"} else { lappend lnr [list $lnd $s $sw $pins $d] }; incr lnd }
if {$lnd} { refinePlace; setEcoMode -reset
  setEcoMode -honorDontTouch true -updateTiming false -refinePlace false; foreach e $lnr { lassign $e k s sw pins d; set s2 [sl -late -to [get_pins $pins]]; set w2 [get_property [get_pins [lindex $pins 0]] slew_max_rise]; set bad [expr {$s2 < $s && $s2+$::lnk < 0.05}]
    puts [format "V7 LONGNET %s slack %+.3f > %+.3f slew %.3f > %s%s" $d [expr {$s+$::lnk}] [expr {$s2+$::lnk}] $sw $w2 [expr {$bad ? " removed again" : ""}]]
    if {$bad} { set in {}; foreach i [dbGet -e top.insts.name *V7_LN_${k}_*] {lappend in [lindex $i 0]}; if {[catch {ecoDeleteRepeater -inst $in} m]} {puts "V7 LONGNET remove failed $k $m"} } }; flush stdout
  refinePlace; setEcoMode -reset; ln_fail out/ln_after.tsv; tsum ln_after; checkPlace out/ln_place.rpt; puts "V7 LONGNET place [lindex [split [exec cat out/ln_place.rpt] \n] end-1] overflow"; cong longnet; saveDesign DBS/longnet; saveNetlist out/st_longnet.v -excludeLeafCell }
qcount after_longnet
