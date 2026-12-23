# worst slack into om / hor / rem / od after placement at P, uncertainty 0, minus the earlier clock planned in EARLY / OUTINS; from registers (decides) and from the inputs (i_rst; gains the tree delay later)
# om_reg*:x leaves EARLY when om is below 0 with x included (rule of 4d44f7ae, 12/23)
if {[catch {
  set oc [lindex [get_property [get_clocks i_clk] period] 0]; set k [expr {$::P-$oc+0.1-$::padj}]; set ex 0.0
  foreach e [envd EARLY {}] { lassign [split $e :] g v; if {[string match om_reg* $g]} {set ex $v} }
  foreach {g v} [list om_reg* $ex hor_reg* 0.0 rem_reg* 0.0 u_dp/ok8_reg_* 0.12 od_reg* [envd OUTINS 0.50]] {
    set n [eflops $g]; if {![llength $n]} {puts "V7 OMCHK $g no flops"; continue}
    foreach {tag src} [list regs [all_registers] inputs [all_inputs]] {
      set c [report_timing -collection -late -from $src -to [get_cells $n] -max_paths 1]; if {![sizeof_collection $c]} {puts "V7 OMCHK $g from $tag: no path"; continue}
      set s [expr {[get_property $c slack]+$k}]; if {$tag eq "regs"} {set omw($g) [expr {$s-$v}]}
      puts [format "V7 OMCHK %s from %s flops %d slack %+.3f with %.2f early %+.3f  %s -> %s" $g $tag [llength $n] $s $v [expr {$s-$v}] [get_object_name [get_property $c launching_point]] [get_object_name [get_property $c capturing_point]]] } }
  if {$ex > 0 && [info exists omw(om_reg*)] && $omw(om_reg*) < 0} { set r {}; foreach e $::env(EARLY) { if {![string match om_reg* $e]} {lappend r $e} }; set ::env(EARLY) $r; puts "V7 OMCHK om_reg taken out of EARLY: $r" 
  } else { puts "V7 OMCHK EARLY unchanged" } } m]} { puts "V7 OMCHK failed: $m" }
catch { foreach g {rem hor om} { report_timing -late -from [all_registers] -to [get_cells [eflops ${g}_reg*]] -max_paths 5 -path_type full_clock > out/${g}_place.rpt } }
# key-read select ok8 clocked 0.12 earlier (4d44f7ae, 12/23): added here when the EARLY string of the run does not have it yet
if {[catch { set n [eflops u_dp/ok8_reg_*]
  if {[llength $n]} { set c [report_timing -collection -early -from [get_cells $n] -max_paths 1]
    if {[sizeof_collection $c]} {puts [format "V7 OMCHK hold from ok8 before the tree %+.3f, with 0.12 early %+.3f -> %s" [get_property $c slack] [expr {[get_property $c slack]-0.12}] [get_object_name [get_property $c capturing_point]]]}
    if {![string match *ok8_reg* $::env(EARLY)]} { append ::env(EARLY) " u_dp/ok8_reg_*:0.12"; puts "V7 OMCHK u_dp/ok8_reg_*:0.12 added to EARLY" } } } m]} { puts "V7 OMCHK ok8 failed: $m" }
puts "V7 OMCHK EARLY $::env(EARLY)"
flush stdout
unset -nocomplain omw c s g v n e m r ex oc tag src
# v7.4: queue ends and seam registers after placement, report only (one worst path per endpoint)
if {[catch { set oc [lindex [get_property [get_clocks i_clk] period] 0]; set k [expr {$::P-$oc+0.1-$::padj}]
  foreach g {s0f_reg* s0g_reg* zmf_reg* zmg_reg* fa_reg* ga_reg* fm_reg* gm_reg* ipf_reg* ipg_reg*} {
    set n [eflops $g]; if {![llength $n]} {puts "V7 SEAMCHK $g no flops"; continue}
    foreach {tag src} [list regs [all_registers] inputs [all_inputs]] {
      set c [report_timing -collection -late -from $src -to [get_cells $n] -max_paths 200]; if {![sizeof_collection $c]} {continue}
      set b 0; set w 99; set t ""; foreach_in_collection x $c { set s [expr {[get_property $x slack]+$k}]; if {$s < 0} {incr b}; if {$s < $w} {set w $s; set t "[get_object_name [get_property $x launching_point]] -> [get_object_name [get_property $x capturing_point]]"} }
      puts [format "V7 SEAMCHK %s from %s flops %d worst %+.3f below 0: %d  %s" $g $tag [llength $n] $w $b $t] } } } m]} { puts "V7 SEAMCHK failed: $m" }
flush stdout
unset -nocomplain oc k g n c b w t s x m tag src
