source physical.tcl
source pincheck.tcl
source route.tcl
source qn3.tcl
# O2 12/17 eco8 (MAIN): a14c 97r 8650-lt15 TA DB, route-in-loop data ECO at $O2PER (default 1.600). From eco7, 8710-only FE_OCPC6111 step removed.
# O2 eco7 header: Lists from this DB's own 1.600 guide paths (agg_r97, Liberty+SI add).
# zero-width items -> wide upsizes (+push of plain data cells) -> A77 swaps -> route touched -> post-route verify/revert. Clock untouched.
set ::dsr [dbGet [dbGet -p2 top.insts.cell.name sram_1024x8_t13].name]
set clockref [clock_map]
setNanoRouteMode -routeAllowPinAsFeedthrough false
deleteFiller -prefix FILLER
source size.tcl
source swap.tcl
source apply.tcl
set ::o2per [expr {[info exists ::env(O2PER)] ? $::env(O2PER) : 1.600}]
g2per $::o2per
puts "O2 PER $::o2per"
a1_mode sizing
proc o2_near_free {inst} {
  lassign [o3_box $inst] a b c d; set w [expr {$c-$a}]
  set best 1e9; set bx {}
  foreach r [dbGet top.fPlan.rows] { lassign [lindex [dbGet $r.box] 0] x1 y1 x2 y2
    if {abs($y1-$b) > 15} continue
    for {set x [expr {max($x1, $a-25.0)}]} {$x+$w <= min($x2, $a+25.0)} {set x [expr {$x+0.46}]} {
      set dist [expr {abs($x-$a)+abs($y1-$b)}]; if {$dist >= $best} continue
      if {[o3_free $inst [list $x $y1 [expr {$x+$w}] $y2]]} {set best $dist; set bx [list $x $y1 [dbGet $r.orient]]} } }
  if {$bx eq {}} {return 0}
  lassign $bx x y o; placeInstance $inst $x $y $o; dbSet [ip $inst].pStatus placed; return 1
}
proc o2_free_near_xy {w x0 y0 r} {
  set best 1e9; set bx {}
  foreach row [dbGet top.fPlan.rows] { lassign [lindex [dbGet $row.box] 0] x1 y1 x2 y2
    if {abs($y1-$y0) > $r} continue
    for {set x [expr {max($x1, $x0-$r)}]} {$x+$w <= min($x2, $x0+$r)} {set x [expr {$x+0.46}]} {
      set d [expr {abs($x-$x0)+abs($y1-$y0)}]; if {$d >= $best} continue
      if {[o3_free __none__ [list $x $y1 [expr {$x+$w}] $y2]]} {set best $d; set bx [list $x $y1 [dbGet $row.orient]]} } }
  return $bx
}

a1_mode sizing
# O2 e6 (MAIN): route-in-loop from the e4 DB. Each step = 1 cell or 1 net; route+extract+measure; undo (and re-route) if not better. <=20 steps.
proc s2q {} { set p [report_timing -late -from [get_pins -of_objects [get_cells $::dsr] -filter "lib_pin_name==CLK"] -to [all_registers] -max_paths 1 -collection]; expr {[sizeof_collection $p] ? [get_property $p slack] : 99} }
proc o2_m {} { lassign [r2rs] w n t; list $w $t [sramin] $n [icge] [tbo] [s2q] }
proc o2_fmt {m} { lassign $m w t s n ic tb q; format "r2r %+.4f tns %.3f sramin %+.4f n %d icgE %+.4f tbout %+.4f s2q %+.4f" $w $t $s $n $ic $tb $q }
proc o2_rt {insts nets} { set nn $nets; foreach i $insts { if {[dbGet -e [dbGet -p top.insts.name $i].name] eq ""} continue; dict for {pin n} [mp $i] { if {![dbGet [dbGet -p top.nets.name $n].isClock]} {lappend nn $n} } }
  set nn [lsort -unique $nn]; if {[llength $nn]} { w3route $nn }; extractRC }
set ::o2steps 0; set ::o2kept {}; set ::o2cap [expr {[info exists ::env(O2CAP)] ? $::env(O2CAP) : 30}]
# O2FLOOR (opt-in): a positive wall metric (sramin/icgE/tbout/s2q) may drop >1 ps if it stays >= O2FLOOR. Default 99 = strict MAIN rule.
set ::o2floor [expr {[info exists ::env(O2FLOOR)] ? $::env(O2FLOOR) : 99}]; puts "O2 FLOOR $::o2floor"
# MAIN 12/17 rule: keep a step if its own target (endpoint slack / metric script tgt) improves >= 1.5 ps AND overall r2r WNS, sramin, icgE, tbout, tns
# are each no worse than -1 ps. (replaces min(r2r,sramin), which undid BUFX16 sramin +17 ps and U51343 tns gains)
proc o2_step {desc do undo insts {nets {}} {tgt {sramin}}} {
  if {$::o2steps >= $::o2cap} { puts "O2S6 cap reached, skip $desc"; return 0 }
  incr ::o2steps; set m0 [o2_m]; set g0 [uplevel #0 $tgt]
  setEcoMode -batchMode false -LEQCheck false -honorDontTouch false -refinePlace false -updateTiming true
  if {[catch {uplevel #0 $do} e]} { puts "O2S6 $::o2steps $desc DO-FAIL $e"; catch {uplevel #0 $undo}; setEcoMode -reset; return 0 }
  setEcoMode -reset
  o2_rt [uplevel #0 [list subst $insts]] $nets; set m1 [o2_m]; set g1 [uplevel #0 $tgt]
  set ok [expr {$g1 >= $g0 + 0.0015}]
  foreach a $m0 b $m1 k {w t s n ic tb q} { if {$k ne "n" && $b < $a - 0.001 && !($k in {s ic tb q} && $b >= $::o2floor)} {set ok 0} }
  puts "O2S6 $::o2steps $desc [expr {$ok?"KEEP":"UNDO"}] tgt $g0 -> $g1 | [o2_fmt $m0] -> [o2_fmt $m1]"
  if {!$ok} { set ri [uplevel #0 [list subst $insts]]
    setEcoMode -batchMode false -LEQCheck false -honorDontTouch false -refinePlace false -updateTiming true
    uplevel #0 $undo; setEcoMode -reset; o2_rt $ri $nets; puts "O2S6 $::o2steps after-undo [o2_fmt [o2_m]]" } else { lappend ::o2kept $desc }
  flush stdout; return $ok
}
proc o2_ep {e} { get_property [report_timing -late -to [get_pins $e] -max_paths 1 -collection] slack }
extractRC
puts "O3 START [o2_fmt [o2_m]] icgE [icge] tbout [tbo] low [low]"
# O2 e6b: e6 showed (place X bug) FE_OCPC6111 BUFX16 gives sramin -0.030 -> -0.011; repeaters/moves lose after route. Make room by moving <=2 neighbours.
proc o2_ovl {i box} { lassign $box x1 y1 x2 y2; set ov {}
  foreach o [dbQuery -areas [list [expr {$x1+0.001}] [expr {$y1+0.001}] [expr {$x2-0.001}] [expr {$y2-0.001}]] -objType inst] { set n [dbGet $o.name]; if {$n ne $i} {lappend ov $n} }
  return $ov }
proc o2_movable {n} { set m [dbGet [ip $n].cell.name]; expr {![o3_seq $m] && ![o3_clocky $n] && [dbGet [ip $n].pStatus] eq "placed"} }
proc o2_room {i} {
  # after a master change: in place if free; else best nearby position (+-10 um x, +-1 row) whose overlaps are <=2 movable data cells; move those to nearest free slots
  if {[o3_fit $i]} {return 1}
  lassign [o3_box $i] a b c d; set w [expr {$c-$a}]; set h [expr {$d-$b}]
  set best {}; set bs 1e9
  foreach dy [list 0 $h -$h] { set y [expr {$b+$dy}]
    foreach r [dbGet top.fPlan.rows] { lassign [lindex [dbGet $r.box] 0] rx1 ry1 rx2 ry2; if {abs($ry1-$y) > 0.01} continue
      for {set x [expr {max($rx1,$a-10.0)}]} {$x+$w <= min($rx2,$a+10.0)} {set x [expr {$x+0.46}]} {
        set ov [o2_ovl $i [list $x $y [expr {$x+$w}] [expr {$y+$h}]]]; if {[llength $ov] > 2} continue
        set okm 1; foreach n $ov { if {![o2_movable $n]} {set okm 0; break} }; if {!$okm} continue
        set sc [expr {abs($x-$a)+abs($dy) + 5.0*[llength $ov]}]
        if {$sc < $bs} {set bs $sc; set best [list $x $y [dbGet $r.orient] $ov]} } } }
  if {$best eq {}} {error "room: none within 10um"}
  lassign $best x y o ov
  placeInstance $i $x $y $o; dbSet [ip $i].pStatus placed
  foreach n $ov { lappend ::o2moved [list $n {*}[lrange [o3_box $n] 0 1] [dbGet [ip $n].orient]]; if {![o2_near_free $n]} {error "room: no slot for $n"} }
  return [o3_free $i [o3_box $i]]
}
proc o2_unroom {} { foreach k $::o2moved { lassign $k n x y o; placeInstance $n $x $y $o; dbSet [ip $n].pStatus placed }; set ::o2moved {} }
proc o2_size_step {i c {tgt {sramin}}} {
  set m0 [dbGet [ip $i].cell.name]; lassign [lrange [o3_box $i] 0 1] x0 y0; set o0 [dbGet [ip $i].orient]
  set ::o2moved {}
  set do "set ::o2moved {}; ecoChangeCell -inst $i -cell $c; if {!\[o2_room $i\]} {error noroom}"
  set undo "ecoChangeCell -inst $i -cell $m0; placeInstance $i $x0 $y0 $o0; dbSet \[ip $i\].pStatus placed; o2_unroom"
  # route list: the cell + any moved neighbours (known only after do) -> pass via global
  return [o2_step "$i $m0->$c" $do $undo "\[concat [list $i] \[lmap k \$::o2moved {lindex \$k 0}\]\]" {} $tgt]
}
# steps: worst r2r endpoints (not sramin), one pre-screened single upsize each (room via <=2 neighbour moves), then route-in-loop
set eps {}
foreach_in_collection p [report_timing -late -from [all_registers] -to [all_registers] -max_paths 200 -nworst 1 -unique_pins -max_slack 0 -collection] {
  set e [get_object_name [get_property $p capturing_point]]; if {[string match "G_*u_*" $e]} continue; if {[lsearch $eps $e] < 0} {lappend eps $e} }
puts "O2S6 endpoints [llength $eps]: [lrange $eps 0 19]"
set ::o2done {}
foreach e $eps { for {set rd 0} {$rd < 3} {incr rd} {
  if {$::o2steps >= $::o2cap} break
  set p [report_timing -late -to [get_pins $e] -max_paths 1 -collection]; set s0 [get_property $p slack]; if {$s0 >= 0} break
  set w0 [r2rw]; set best [list $s0 {}]
  set cells {}
  foreach_in_collection tp [get_property $p timing_points] { set c [get_object_name [get_cells -of_objects [get_property $tp pin]]]; if {[lsearch $cells $c] < 0} {lappend cells $c} }
  foreach c $cells {
    if {$c in $::o2done || [dbGet -e [dbGet -p top.insts.name $c].name] eq ""} continue
    set m0 [dbGet [ip $c].cell.name]; if {[o3_seq $m0] || [o3_clocky $c] || [string match "sram*" $m0]} continue
    set m1 [o3_next $m0]; if {$m1 eq ""} { puts "O2S6 nonext $e $c $m0"; continue }
    lassign [lrange [o3_box $c] 0 1] x0 y0; set o0 [dbGet [ip $c].orient]
    setEcoMode -batchMode false -LEQCheck false -honorDontTouch true -refinePlace false -updateTiming true
    set ::o2moved {}; ecoChangeCell -inst $c -cell $m1
    if {[catch {o2_room $c} ok] || !$ok} { set s1 -9; set w1 -9 } else { set s1 [get_property [report_timing -late -to [get_pins $e] -max_paths 1 -collection] slack]; set w1 [r2rw] }
    ecoChangeCell -inst $c -cell $m0; placeInstance $c $x0 $y0 $o0; dbSet [ip $c].pStatus placed; o2_unroom; setEcoMode -reset
    if {$s1 > -9} { puts "O2S6 screen $e $c $m0->$m1 ep $s0 -> $s1 wns $w0 -> $w1" } else { puts "O2S6 noroom $e $c $m0->$m1 ($ok)" }
    if {$s1 > [lindex $best 0] + 0.003 && $w1 >= $w0 - 0.0005} { set best [list $s1 [list $c $m1]] }
  }
  lassign $best sb k
  if {$k eq {}} { puts "O2S6 $e no candidate"; break }
  lassign $k c m1
  if {![o2_size_step $c $m1 [list o2_ep $e]]} { lappend ::o2done $c; break }
} }
# --- later steps (O3 SRAM->iqr fixes) go in steps6b.tcl if present
if {[file exists steps6b.tcl]} { source steps6b.tcl }
puts "O2S6 kept [llength $::o2kept]: $::o2kept"
puts "O3 VERIFIED [o2_fmt [o2_m]] icgE [icge] tbout [tbo] low [low]"

# O2 e4: DRC repair after the touched-net ECO route (e1/e2: upsized/moved pins short with unselected nets' M1 wires)
proc o2_drcn {} { verify_drc -limit 10000 -report out/o2_drc.rpt > /dev/null; set n 0; catch {set n [llength [dbGet top.markers.subType]]}; return $n }
for {set k 0} {$k < 3} {incr k} {
  set nd [o2_drcn]; puts "O2DRC pass $k markers $nd"
  if {$nd == 0} break
  if {[catch {ecoRoute -fix_drc} e]} {
    puts "O2DRC ecoRoute -fix_drc unsupported ($e); rerouting marker nets"
    set nets {}
    foreach l [split [read [set fh [open out/o2_drc.rpt]]] \n] { foreach {- n} [regexp -all -inline {Net (\S+)} $l] { if {![dbGet [dbGet -p top.nets.name $n].isClock]} {lappend nets $n} } }
    close $fh
    if {[llength $nets]} { w3route $nets }
  }
}
extractRC
lassign [r2rs] w n t; puts "O2DRC done markers [o2_drcn] r2r $w n $n tns $t sramin [sramin]"
update_constraint_mode -name func_mode -sdc_files [list [file normalize SCE_apr.sdc]]
set_interactive_constraint_modes [all_constraint_modes -active]
reset_clock_latency -source [get_ports i_clk] -clock [get_clocks i_clk]
set_propagated_clock [all_clocks]
set_interactive_constraint_modes {}
set_analysis_view -setup {av_max} -hold {av_min av_max}
addFiller -cell {FILL64 FILL32 FILL16 FILL8 FILL4 FILL2 FILL1} -prefix FILLER
if {[clock_map] ne $clockref} {error "clock map changed"}
a1_mode postecomode

