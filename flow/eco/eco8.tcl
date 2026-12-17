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
# e8e: every move goes through o2_pi so the step can reroute all touched cells (e8d: move+restore without reroute left conn opens)
set ::o2touched {}
proc o2_pi {n x y o} { lappend ::o2touched $n; placeInstance $n $x $y $o; dbSet [ip $n].pStatus placed }
# e8f: placeInstance leaves the cell FIXED; e8e DO-FAIL path (o2_pi without dbSet) then made the undo ecoChangeCell skip (IMPOPT-3585) -> 14 upsized cells left overlapping
proc o2_grid {lo rx1 sw} { expr {$rx1 + ceil(($lo-$rx1)/$sw - 1e-6)*$sw} }
proc o2_near_free {inst {rx 25.0} {ry 15}} {
  lassign [o3_box $inst] a b c d; set w [expr {$c-$a}]
  set best 1e9; set bx {}
  foreach r [dbGet top.fPlan.rows] { lassign [lindex [dbGet $r.box] 0] x1 y1 x2 y2
    if {abs($y1-$b) > $ry} continue
    for {set x [o2_grid [expr {max($x1, $a-$rx)}] $x1 [dbGet $r.site.size_x]]} {$x+$w <= min($x2, $a+$rx)} {set x [expr {$x+0.46}]} {
      set dist [expr {abs($x-$a)+abs($y1-$b)}]; if {$dist >= $best} continue
      if {[o3_free $inst [list $x $y1 [expr {$x+$w}] $y2]]} {set best $dist; set bx [list $x $y1 [dbGet $r.orient]]} } }
  if {$bx eq {}} {return 0}
  lassign $bx x y o; o2_pi $inst $x $y $o; dbSet [ip $inst].pStatus placed; return 1
}
proc o2_free_near_xy {w x0 y0 r} {
  set best 1e9; set bx {}
  foreach row [dbGet top.fPlan.rows] { lassign [lindex [dbGet $row.box] 0] x1 y1 x2 y2
    if {abs($y1-$y0) > $r} continue
    for {set x [o2_grid [expr {max($x1, $x0-$r)}] $x1 [dbGet $row.site.size_x]]} {$x+$w <= min($x2, $x0+$r)} {set x [expr {$x+0.46}]} {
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
proc o2_conn {} { verifyConnectivity -type all -error 100000 -warning 100000 -report out/o2_conn.rpt > /dev/null; set n 0; set f [open out/o2_conn.rpt]; foreach l [split [read $f] \n] { if {[string match {Net *} $l]} {incr n} }; close $f; return $n }
# e8h: reroute every net that verifyConnectivity flags (opens left by refinePlace moves outside the diff window / undo of big native moves)
proc o2_connfix {} { set n [o2_conn]; if {$n == 0} {return 0}
  set nets {}; set f [open out/o2_conn.rpt]; foreach l [split [read $f] \n] { if {[regexp {^Net (\S+?)[:,]? } $l -> nn]} { set nn [string trimright $nn ":,"]; set ne [string map {[ \\[ ] \\]} $nn]; set np [dbGet -e -p top.nets.name $ne]; if {$np ne "" && ![dbGet $np.isClock]} {lappend nets $ne} } }; close $f
  set nets [lsort -unique $nets]; puts "O2CONNFIX $n opens, delete+reroute [llength $nets] nets: [lrange $nets 0 9]"; if {[llength $nets]} { foreach nn $nets { catch {editDelete -net $nn} }; w3route $nets; extractRC }; set n2 [o2_conn]; puts "O2CONNFIX after $n2"; return $n2 }
set ::o2guard {}
set ::o2drift [expr {[info exists ::env(O2DRIFT)] ? $::env(O2DRIFT) : 0.003}]; set ::o2relax [expr {[info exists ::env(O2RELAX)] ? $::env(O2RELAX) : 0}]; set ::o2steps 0; set ::o2kept {}; set ::o2cap [expr {[info exists ::env(O2CAP)] ? $::env(O2CAP) : 30}]
# O2FLOOR (opt-in): a positive wall metric (sramin/icgE/tbout/s2q) may drop >1 ps if it stays >= O2FLOOR. Default 99 = strict MAIN rule.
set ::o2floor [expr {[info exists ::env(O2FLOOR)] ? $::env(O2FLOOR) : 99}]; puts "O2 FLOOR $::o2floor"
# MAIN 12/17 rule: keep a step if its own target (endpoint slack / metric script tgt) improves >= 1.5 ps AND overall r2r WNS, sramin, icgE, tbout, tns
# are each no worse than -1 ps. (replaces min(r2r,sramin), which undid BUFX16 sramin +17 ps and U51343 tns gains)
# MAIN 12/17 (2nd GPT consult): O2GAP=1 -> rank and keep on the gap sum G = sum over r2r endpoints of max(0, O2GAPT - slack) (O2GAPT default 0.002).
# Screens score candidates by -G; a step is kept when G reaches a new low (G < best - O2GAPEPS, default 0.0005) with conn/guards/walls as before
# (r2r WNS, tns and n are not separate keep terms in this mode). Each new low is saved to DBS/best_gap.dat (previous one removed) so noise in later
# steps can never take the run below its best state; O2GAP lines log G per step.
set ::o2gapmode [expr {[info exists ::env(O2GAP)] && $::env(O2GAP)}]; set ::o2gapT [expr {[info exists ::env(O2GAPT)] ? $::env(O2GAPT) : 0.002}]
set ::o2gapeps [expr {[info exists ::env(O2GAPEPS)] ? $::env(O2GAPEPS) : 0.0005}]
proc o2_gap {} { set g 0.0; foreach_in_collection p [report_timing -late -from [all_registers] -to [all_registers] -max_paths 100000 -nworst 1 -unique_pins -max_slack $::o2gapT -collection] { set g [expr {$g + $::o2gapT - [get_property $p slack]}] }; return $g }
proc o2_gscore {s} { expr {$::o2gapmode ? -[o2_gap] : $s} }
proc o2_gapsave {g} { set ::o2gapbest $g; if {[info exists ::env(O2GAPNOSAVE)] && $::env(O2GAPNOSAVE)} return
  catch {file delete -force DBS/best_gap.dat DBS/best_gap.dat.dat}; if {[catch {saveDesign DBS/best_gap.dat} e]} { puts "O2GAP save failed: $e" } else { puts "O2GAP BEST saved G [format %.4f $g] step $::o2steps" } }
# MAIN 12/17 (Astra a1f06514): O2RELOAD=1 -> an undone step does not run its undo + reroute (s4d: plq0 undo still drifted 4 ps); the design is
# restored from DBS/o2cur.dat, which is saved at the start and after every KEEP. Same session setup as export.tcl + eco8 head.
set ::o2reload [expr {[info exists ::env(O2RELOAD)] && $::env(O2RELOAD)}]
proc o2_rsave {} { if {!$::o2reload} return; catch {file delete -force DBS/o2cur.dat}; saveDesign DBS/o2cur.dat; puts "O2RELOAD saved step $::o2steps" }
proc o2_reload {} {
  restoreDesign DBS/o2cur.dat SCE
  setMultiCpuUsage -localCpu 3; a1_mode initial
  setAnalysisMode -analysisType onChipVariation -cppr both; setExtractRCMode -engine postRoute -coupled true
  set_analysis_view -setup {av_max} -hold {av_min av_max}
  setNanoRouteMode -routeAllowPinAsFeedthrough false; g2per $::o2per; a1_mode sizing; extractRC
  set ::o2moved {}; set ::o2touched {}
  puts "O2RELOAD restored [o2_fmt [o2_m]]" }
proc o2_step {desc do undo insts {nets {}} {tgt {sramin}}} {
  if {$::o2steps >= $::o2cap} { puts "O2S6 cap reached, skip $desc"; return 0 }
  incr ::o2steps; set m0 [o2_m]; set g0 [uplevel #0 $tgt]; set c0 [o2_conn]; set ::o2touched {}; set x0 [expr {$::o2guard ne {} ? [uplevel #0 $::o2guard] : {}}]
  setEcoMode -batchMode false -LEQCheck false -honorDontTouch false -refinePlace false -updateTiming true
  if {[catch {uplevel #0 $do} e]} { puts "O2S6 $::o2steps $desc DO-FAIL $e"; if {$::o2reload} { setEcoMode -reset; o2_reload; return 0 }; catch {uplevel #0 $undo}; setEcoMode -reset; set tt [lsort -unique $::o2touched]; if {[llength $tt]} { o2_rt $tt {} }; set cx [o2_conn]; if {$cx > $c0} { set cx [o2_connfix] }; puts "O2CONN $::o2steps dofail touched [llength $tt] $cx"; return 0 }
  setEcoMode -reset
  o2_rt [lsort -unique [concat [uplevel #0 [list subst $insts]] $::o2touched]] $nets; set m1 [o2_m]; set g1 [uplevel #0 $tgt]; set c1 [o2_conn]; if {$c1 > $c0} { set c1 [o2_connfix] }
  set ok [expr {$g1 >= $g0 + 0.0015 && $c1 <= $c0}]
  puts "O2KEEPDBG $::o2steps tgt [expr {$g1 >= $g0 + 0.0015}] conn [expr {$c1 <= $c0}] m0 {$m0} m1 {$m1} x0 {$x0}"
  if {$::o2gapmode} { set G1 [o2_gap]; set ok [expr {$G1 < $::o2gapbest - $::o2gapeps && $c1 <= $c0}]; puts "O2GAP $::o2steps G [format %.4f $G1] best [format %.4f $::o2gapbest]" }
  if {$::o2guard ne {}} { set x1 [uplevel #0 $::o2guard]; foreach a $x0 b $x1 { lassign $a nm v0 fl; lassign $b - v1; if {!($v1 >= $v0 - 0.001 - 1e-6 || $v1 >= $fl - 1e-6)} {set ok 0}; puts "O2GUARD $::o2steps $nm $v0 -> $v1 (floor $fl)" } }
  puts "O2CONN $::o2steps $c0 -> $c1"
  # MAIN 12/17 13:3x: O2RELAX=1 -> keep = target >=1.5 ps, tns not worse, n not more, walls as before (global r2r WNS may move; a WNS repair round follows)
  foreach a $m0 b $m1 k {w t s n ic tb q} { if {($::o2relax || $::o2gapmode) && $k eq "w"} continue; if {$::o2gapmode && $k in {t n}} continue; if {$::o2relax && $k eq "n" && $b > $a} {set ok 0}; if {$k ne "n" && $b < $a - 0.001 - 1e-6 && !($k in {s ic tb q} && $b >= $::o2floor - 1e-6)} {set ok 0} }
  puts "O2S6 $::o2steps $desc [expr {$ok?"KEEP":"UNDO"}] tgt $g0 -> $g1 | [o2_fmt $m0] -> [o2_fmt $m1]"
  if {!$ok && $::o2reload} { o2_reload; flush stdout; return 0 }
  if {!$ok} { set ri [lsort -unique [concat [uplevel #0 [list subst $insts]] $::o2touched]]
    setEcoMode -batchMode false -LEQCheck false -honorDontTouch false -refinePlace false -updateTiming true
    uplevel #0 $undo; setEcoMode -reset; o2_rt $ri $nets; set cu [o2_conn]; if {$cu > $c0} { set cu [o2_connfix] }; set mu [o2_m]; puts "O2S6 $::o2steps after-undo [o2_fmt $mu] conn $cu"; if {$::o2gapmode} { set Gu [o2_gap]; puts "O2GAP $::o2steps after-undo G [format %.4f $Gu] best [format %.4f $::o2gapbest]"; if {$Gu > $::o2gapbest + 0.010} { puts "O2GAP drift stop: after-undo G exceeds best by >10 ps"; set ::o2cap $::o2steps } }
    # e8p: undo of big native moves drifted r2r -0.009 -> -0.080 across steps; stop the loop at the first drift > O2DRIFT (default 3 ps)
    if {[lindex $mu 0] < [lindex $m0 0] - $::o2drift} { puts "O2DRIFT stop at step $::o2steps r2r [lindex $m0 0] -> [lindex $mu 0]"; set ::o2cap $::o2steps } } else { lappend ::o2kept $desc; if {$::o2gapmode} { o2_gapsave $G1 }; o2_rsave }
  flush stdout; return $ok
}
proc o2_ep {e} { get_property [report_timing -late -to [get_pins $e] -max_paths 1 -collection] slack }
extractRC
puts "O2CONN start [o2_conn]"
if {[o2_conn] > 0} { o2_connfix }
puts "O3 START [o2_fmt [o2_m]] icgE [icge] tbout [tbo] low [low]"
o2_rsave
if {$::o2gapmode} { set ::o2gapbest [o2_gap]; puts "O2GAP START G [format %.4f $::o2gapbest] T $::o2gapT" }
# O2 e6b: e6 showed (place X bug) FE_OCPC6111 BUFX16 gives sramin -0.030 -> -0.011; repeaters/moves lose after route. Make room by moving <=2 neighbours.
proc o2_ovl {i box} { lassign $box x1 y1 x2 y2; set ov {}
  foreach o [dbQuery -areas [list [expr {$x1+0.001}] [expr {$y1+0.001}] [expr {$x2-0.001}] [expr {$y2-0.001}]] -objType inst] { set n [dbGet $o.name]; if {$n ne $i} {lappend ov $n} }
  return $ov }
proc o2_movable {n} { set m [dbGet [ip $n].cell.name]; expr {![o3_seq $m] && ![o3_clocky $n] && [dbGet [ip $n].pStatus] eq "placed"} }
set ::o2rx [expr {[info exists ::env(O2ROOMX)] ? $::env(O2ROOMX) : 10.0}]; set ::o2rn [expr {[info exists ::env(O2ROOMN)] ? $::env(O2ROOMN) : 2}]
proc o2_room {i} {
  # after a master change: in place if free; else best nearby position (+-10 um x, +-1 row) whose overlaps are <=2 movable data cells; move those to nearest free slots
  if {[o3_fit $i]} {return 1}
  lassign [o3_box $i] a b c d; set w [expr {$c-$a}]; set h [expr {$d-$b}]
  set best {}; set bs 1e9
  foreach dy [list 0 $h -$h] { set y [expr {$b+$dy}]
    foreach r [dbGet top.fPlan.rows] { lassign [lindex [dbGet $r.box] 0] rx1 ry1 rx2 ry2; if {abs($ry1-$y) > 0.01} continue
      for {set x [o2_grid [expr {max($rx1,$a-$::o2rx)}] $rx1 [dbGet $r.site.size_x]]} {$x+$w <= min($rx2,$a+$::o2rx)} {set x [expr {$x+0.46}]} {
        set ov [o2_ovl $i [list $x $y [expr {$x+$w}] [expr {$y+$h}]]]; if {[llength $ov] > $::o2rn} continue
        set okm 1; foreach n $ov { if {![o2_movable $n]} {set okm 0; break} }; if {!$okm} continue
        set sc [expr {abs($x-$a)+abs($dy) + 5.0*[llength $ov]}]
        if {$sc < $bs} {set bs $sc; set best [list $x $y [dbGet $r.orient] $ov]} } } }
  if {$best eq {}} { if {[o2_slide $i]} {return 1}; if {[info exists ::o2nat] && [o2_native $i {*}$::o2nat]} {return 1}; error "room: none within $::o2rx um / $::o2rn movable" }
  lassign $best x y o ov
  o2_pi $i $x $y $o; dbSet [ip $i].pStatus placed
  foreach n $ov { lappend ::o2moved [list $n {*}[lrange [o3_box $n] 0 1] [dbGet [ip $n].orient]]; if {![o2_near_free $n]} { o2_unroom; o2_pi $i $a $b [dbGet [ip $i].orient]; if {[o2_slide $i]} {return 1}; if {[info exists ::o2nat] && [o2_native $i {*}$::o2nat]} {return 1}; error "room: no slot for $n (slide+native failed)" } }
  return [o3_free $i [o3_box $i]]
}

# O2 e8c: row-slide fallback for o2_room. Keep the resized cell in its row; push the adjacent movable cells on one side by just the overlap
# (site-snapped), up to O2SLIDEN cells / O2ROOMX um; pick the side that moves fewer cells. Records moves in ::o2moved for o2_unroom.
set ::o2sn [expr {[info exists ::env(O2SLIDEN)] ? $::env(O2SLIDEN) : 6}]
proc o2_rowof {y} { foreach r [dbGet top.fPlan.rows] { lassign [lindex [dbGet $r.box] 0] rx1 ry1 rx2 ry2; if {abs($ry1-$y) < 0.01} {return [list $rx1 $rx2 [dbGet $r.site.size_x]]} }; return {} }
proc o2_snap {x rx1 sw dir} { set k [expr {($x-$rx1)/$sw}]; set k [expr {$dir > 0 ? ceil($k-1e-6) : floor($k+1e-6)}]; expr {$rx1 + $k*$sw} }
proc o2_slide_plan {i x0 dir} {
  # returns {ix moves} or {} ; i placed with left edge x0 (dir>0 pushes right side) or right edge x0 (dir<0 pushes left)
  lassign [o3_box $i] a b c d; set w [expr {$c-$a}]; set h [expr {$d-$b}]
  set ro [o2_rowof $b]; if {$ro eq {}} {return {}}; lassign $ro rx1 rx2 sw
  if {$dir > 0} { set ix $x0; set edge [expr {$x0+$w}] } else { set ix [expr {$x0-$w}]; set edge $ix }
  if {$ix < $rx1-1e-6 || $ix+$w > $rx2+1e-6} {return {}}
  set lo [expr {$dir > 0 ? $ix : $ix - $::o2rx - 40.0}]; set hi [expr {$dir > 0 ? $ix+$w+$::o2rx+40.0 : $ix+$w}]
  set cs {}
  foreach o [dbQuery -areas [list $lo [expr {$b+0.001}] $hi [expr {$d-0.001}]] -objType inst] { set n [dbGet $o.name]; if {$n eq $i} continue
    lassign [o3_box $n] p q r t; lappend cs [list $n $p $r] }
  set cs [lsort -real -index [expr {$dir > 0 ? 1 : 2}] [expr {$dir > 0 ? "-increasing" : "-decreasing"}] $cs]
  set mv {}
  foreach e $cs { lassign $e n p r
    if {$dir > 0} { if {$p >= $edge-1e-6} break } else { if {$r <= $edge+1e-6} break }
    if {![o2_movable $n] || [llength $mv] >= $::o2sn} {return {}}
    set cw [expr {$r-$p}]
    if {$dir > 0} { set nx [o2_snap $edge $rx1 $sw 1]; if {$nx+$cw > $rx2+1e-6 || $nx-$p > $::o2rx} {return {}}; set edge [expr {$nx+$cw}] } \
    else { set nx [o2_snap [expr {$edge-$cw}] $rx1 $sw -1]; if {$nx < $rx1-1e-6 || $p-$nx > $::o2rx} {return {}}; set edge $nx }
    lappend mv [list $n $nx] }
  return [list $ix $mv]
}
proc o2_slide {i} {
  lassign [o3_box $i] a b c d; set o [dbGet [ip $i].orient]
  set best {}
  set rn $c; foreach x [dbQuery -areas [list [expr {$a+0.001}] [expr {$b+0.001}] [expr {$c-0.001}] [expr {$d-0.001}]] -objType inst] { set n [dbGet $x.name]; if {$n eq $i} continue; set p [lindex [o3_box $n] 0]; if {$p > $a+0.001 && $p < $rn} {set rn $p} }
  foreach pl [list [o2_slide_plan $i $a 1] [o2_slide_plan $i $rn -1]] { if {$pl eq {}} continue
    if {$best eq {} || [llength [lindex $pl 1]] < [llength [lindex $best 1]]} {set best $pl} }
  if {$best eq {}} {return 0}
  lassign $best ix mv
  o2_pi $i $ix $b $o; dbSet [ip $i].pStatus placed
  foreach m $mv { lassign $m n nx; lassign [o3_box $n] p q; lappend ::o2moved [list $n $p $q [dbGet [ip $n].orient]]; o2_pi $n $nx $q [dbGet [ip $n].orient]; dbSet [ip $n].pStatus placed }
  set okk [o3_free $i [o3_box $i]]; foreach m $mv { if {![o3_free [lindex $m 0] [o3_box [lindex $m 0]]]} {set okk 0} }
  if {!$okk} { o2_unroom; o2_pi $i $a $b $o; puts "O2SLIDE $i overlap -> reverted"; return 0 }
  puts "O2SLIDE $i moved [llength $mv]"; return 1
}

# O2 e8g: native fallback. Re-apply the master change with ECO refinePlace on (Innovus legalizes), clock sinks/clock cells/SRAM in a +-60 um window
# temporarily FIXED; diff the window to find every moved cell (-> ::o2moved for undo, ::o2touched for reroute). Refuse if > O2NATN cells moved.
set ::o2nn [expr {[info exists ::env(O2NATN)] ? $::env(O2NATN) : 12}]
proc o2_native {i m0 m1} {
  lassign [o3_box $i] a b c d
  set win [list [expr {$a-150}] [expr {$b-40}] [expr {$c+150}] [expr {$d+40}]]
  set snap [dict create]; set fx {}
  foreach o [dbQuery -areas $win -objType inst] { set n [dbGet $o.name]
    dict set snap $n [list {*}[lrange [o3_box $n] 0 1] [dbGet $o.orient] [dbGet $o.cell.name]]
    if {$n ne $i && [dbGet $o.pStatus] eq "placed" && ![o2_movable $n]} { dbSet $o.pStatus fixed; lappend fx $n } }
  setEcoMode -batchMode false -LEQCheck false -honorDontTouch false -refinePlace false -updateTiming true
  ecoChangeCell -inst $i -cell $m0
  setEcoMode -batchMode false -LEQCheck false -honorDontTouch false -refinePlace true -updateTiming true
  set err [catch {ecoChangeCell -inst $i -cell $m1} em]
  setEcoMode -batchMode false -LEQCheck false -honorDontTouch false -refinePlace false -updateTiming true
  foreach n $fx { dbSet [ip $n].pStatus placed }
  set mv {}
  dict for {n v} $snap { if {$n eq $i} continue; lassign $v x y o; lassign [lrange [o3_box $n] 0 1] x2 y2
    if {abs($x2-$x) > 0.001 || abs($y2-$y) > 0.001 || [dbGet [ip $n].orient] ne $o} { lappend mv $n; lappend ::o2moved [list $n $x $y $o]; lappend ::o2touched $n } }
  lappend ::o2touched $i; dbSet [ip $i].pStatus placed
  puts "O2NATIVE $i $m0->$m1 err $err moved [llength $mv] $mv"
  if {$err} {error "native: ecoChangeCell failed $em"}
  if {[dbGet [ip $i].cell.name] ne $m1} {error "native: master not applied"}
  if {[llength $mv] > $::o2nn} {error "native: moved [llength $mv] > $::o2nn"}
  foreach n [concat $i $mv] { if {![o3_free $n [o3_box $n]]} {error "native: overlap at $n"} }
  return 1
}
proc o2_unroom {} { foreach k [lreverse $::o2moved] { lassign $k n x y o; o2_pi $n $x $y $o; dbSet [ip $n].pStatus placed }; set ::o2moved {} }
proc o2_size_step {i c {tgt {sramin}}} {
  set m0 [dbGet [ip $i].cell.name]; lassign [lrange [o3_box $i] 0 1] x0 y0; set o0 [dbGet [ip $i].orient]
  set ::o2moved {}
  set do "set ::o2moved {}; set ::o2nat {$m0 $c}; ecoChangeCell -inst $i -cell $c; if {!\[o2_room $i\]} {error noroom}"
  set undo "dbSet \[ip $i\].pStatus placed; ecoChangeCell -inst $i -cell $m0; o2_pi $i $x0 $y0 $o0; dbSet \[ip $i\].pStatus placed; o2_unroom"
  # route list: the cell + any moved neighbours (known only after do) -> pass via global
  return [o2_step "$i $m0->$c" $do $undo "\[concat [list $i] \[lmap k \$::o2moved {lindex \$k 0}\]\]" {} $tgt]
}
# steps: worst r2r endpoints (not sramin), one pre-screened single upsize each (room via <=2 neighbour moves), then route-in-loop

# O2 e8k (MAIN 12/17 approval): launch-flop same-family drive upgrade, flop stays FIXED at its origin (CK pin rects overlap for R0 DFFHQX2/4/8).
# Room only by moving overlapped data cells (near-free slot, else right-push slide anchored at the flop origin). Guards: leaf-sink + own-fanout hold (av_min),
# CK arrival of the other sinks on the same leaf net (|delta| <= 2 ps), plus the usual r2r/tns/walls. Declared in allow_master (O3_ALLOW_MASTER).
proc o2_ckleaf {f} { set n [dbGet [lindex [dbGet -p [ip $f].instTerms.name $f/CK] 0].net.name]; set s {}
  foreach it [dbGet [dbGet -p top.nets.name $n].instTerms] { if {[dbGet $it.isInput]} { lappend s [dbGet $it.name] } }; list $n $s }
proc o2_hold_of {pins} { set m 9; foreach p $pins { set c [report_timing -early -to [get_pins $p] -max_paths 1 -collection]; if {[sizeof_collection $c]} { set v [get_property $c slack]; if {$v < $m} {set m $v} } }; return $m }
proc o2_flopguard {f} {
  lassign [o2_ckleaf $f] n sinks
  # e8s: own D/SI/RN/SN/E included (capture swaps change the flop own hold)
  set d {}; foreach p $sinks { set i [file dirname $p]; foreach dp [list $i/D $i/SI $i/RN $i/SN $i/E] { if {[dbGet -e [lindex [dbGet -p [ip $i].instTerms.name $dp] 0].name] ne ""} {lappend d $dp} } }
  set hl [o2_hold_of $d]
  set c [report_timing -early -from [get_pins $f/CK] -max_paths 1 -collection]; set ho [expr {[sizeof_collection $c] ? [get_property $c slack] : 9}]
  set dmax 0; foreach p $sinks { if {[file dirname $p] eq $f} continue; set a [get_property [get_pins $p] arrival_max_rise]
    if {[info exists ::o2ck0($p)]} { set dd [expr {abs($a-$::o2ck0($p))}]; if {$dd > $dmax} {set dmax $dd} } else { set ::o2ck0($p) $a } }
  list [list leafhold $hl 0.010] [list fanouthold $ho 0.010] [list ckskew [expr {-$dmax}] -0.002]
}
proc o2_fep {f} { get_property [report_timing -late -from [get_pins $f/CK] -max_paths 1 -collection] slack }
proc o2_flop_room {f} {
  if {[o3_free $f [o3_box $f]]} {return 1}
  set ov [o2_ovl $f [o3_box $f]]
  foreach n $ov { if {![o2_movable $n]} {error "flop room: $n not movable"} }
  set ok 1; foreach n $ov { lappend ::o2moved [list $n {*}[lrange [o3_box $n] 0 1] [dbGet [ip $n].orient]]; if {![o2_near_free $n]} {set ok 0; break} }
  if {$ok && [o3_free $f [o3_box $f]]} {return 1}
  o2_unroom
  lassign [o3_box $f] a b; set pl [o2_slide_plan $f $a 1]; if {$pl eq {}} {error "flop room: slide plan none"}
  foreach mm [lindex $pl 1] { lassign $mm n nx; lassign [o3_box $n] p q; lappend ::o2moved [list $n $p $q [dbGet [ip $n].orient]]; o2_pi $n $nx $q [dbGet [ip $n].orient] }
  if {![o3_free $f [o3_box $f]]} {error "flop room: still overlapped"}
  return 1
}
proc o2_flop_step {f m1} {
  set m0 [dbGet [ip $f].cell.name]
  if {![regexp {^(.*?)X(\d+|L)$} $m0 -> b0] || ![regexp {^(.*?)X(\d+|L)$} $m1 -> b1] || $b0 ne $b1} { puts "O2FLOP $f $m0->$m1 REFUSED (family)"; return 0 }
  set st [dbGet [ip $f].pStatus]; lassign [lrange [o3_box $f] 0 1] x0 y0; set o0 [dbGet [ip $f].orient]
  array unset ::o2ck0; set ::o2guard [list o2_flopguard $f]; o2_flopguard $f
  set do "set ::o2moved {}; dbSet \[ip $f\].pStatus placed; ecoChangeCell -inst $f -cell $m1; dbSet \[ip $f\].pStatus fixed; if {abs(\[lindex \[o3_box $f\] 0\]-$x0)>0.001 || abs(\[lindex \[o3_box $f\] 1\]-$y0)>0.001} {error moved}; o2_flop_room $f"
  set undo "dbSet \[ip $f\].pStatus placed; ecoChangeCell -inst $f -cell $m0; placeInstance $f $x0 $y0 $o0; dbSet \[ip $f\].pStatus $st; o2_unroom"
  set r [o2_step "FLOP $f $m0->$m1" $do $undo "\[concat [list $f] \[lmap k \$::o2moved {lindex \$k 0}\]\]" {} [expr {[info exists ::o2fepT] ? $::o2fepT : [list o2_fep $f]}]]
  set ::o2guard {}; dbSet [ip $f].pStatus $st
  puts "O2FLOP $f $m0->$m1 [expr {$r?"KEPT":"UNDONE"}] master now [dbGet [ip $f].cell.name] status [dbGet [ip $f].pStatus]"
  return $r
}
set ::o2scr [expr {[info exists ::env(O2SCR)] ? $::env(O2SCR) : 0.003}]; puts "O2 SCR $::o2scr"
# MAIN 12/17 (e8t sims: VCS 1-2 ps stricter than guide STA): work every r2r endpoint below O2TGT (default +0.003); keep rule unchanged
set ::o2tgt [expr {[info exists ::env(O2TGT)] ? $::env(O2TGT) : 0.003}]; puts "O2 TGT $::o2tgt"
if {[info exists ::env(O2FLOPS)]} { foreach fm $::env(O2FLOPS) { lassign [split $fm :] f m1; o2_flop_step $f $m1 } }

# O2 e8l: A77 commutative pin swaps (O3 swap.tcl o3_symm/o3_swap1), route-in-loop. Screen = what-if swap of the path pin with each other
# symmetric input of the same cell; best one (>= O2SCR on the endpoint, WNS not worse) goes through o2_step (reroute, keep rule, conn guard).
proc o2_inputs {i} { set r {}; foreach it [dbGet [ip $i].instTerms] { if {[dbGet $it.isInput]} { lappend r [file tail [dbGet $it.name]] } }; return $r }
proc o2_swap_phase {} {
  set eps {}
  foreach_in_collection p [report_timing -late -from [all_registers] -to [all_registers] -max_paths 200 -nworst 1 -unique_pins -max_slack $::o2tgt -collection] {
    set e [get_object_name [get_property $p capturing_point]]; if {[string match "G_*u_*" $e]} continue; if {[lsearch $eps $e] < 0} {lappend eps $e} }
  puts "O2SWAP endpoints [llength $eps]"
  foreach e $eps { for {set rd 0} {$rd < 2} {incr rd} {
    if {$::o2steps >= $::o2cap} return
    set p [report_timing -late -to [get_pins $e] -max_paths 1 -collection]; set s0 [get_property $p slack]; if {$s0 >= $::o2tgt} break
    set w0 [r2rw]; set best [list [o2_gscore $s0] {}]; set scr {}
    foreach_in_collection tp [get_property $p timing_points] { set pin [get_object_name [get_property $tp pin]]; set i [file dirname $pin]; set pn [file tail $pin]
      if {$i eq "." || [dbGet -e [dbGet -p top.insts.name $i].name] eq ""} continue
      set m [dbGet [ip $i].cell.name]; if {![o3_symm $m] || [o3_clocky $i] || [regexp {^(CTS_|FE_USK|clk_gate)} $i]} continue
      if {[lsearch [o2_inputs $i] $pn] < 0} continue
      foreach q [o2_inputs $i] { if {$q eq $pn} continue
        setEcoMode -batchMode false -LEQCheck false -honorDontTouch true -refinePlace false -updateTiming true; o3_swap1 $i $pn $q; set s1 [get_property [report_timing -late -to [get_pins $e] -max_paths 1 -collection] slack]; set w1 [r2rw]; set g1 [o2_gscore $s1]; o3_swap1 $i $pn $q; setEcoMode -reset
        puts "O2SWAP screen $e $i $m $pn<->$q ep $s0 -> $s1 wns $w0 -> $w1"
        lappend scr $i
        if {$g1 > [lindex $best 0] + $::o2scr && ($::o2gapmode || $w1 >= $w0 - 0.0005)} { set best [list $g1 [list $i $pn $q]] } } }
    set wb [r2rw]; set sb0 [o2_ep $e]
    # O3 sw1: swap + swap-back in the screen does not restore timing (cwr_23_7 0.001 -> 0.068 read as the o2_step start). Always reroute the
    # screened cells and re-check the endpoint; o2_step then starts from the routed state.
    if {[llength $scr]} { o2_rt [lsort -unique $scr] {}; o2_connfix; puts "O2SWAP screen restore r2r $w0 -> $wb -> [r2rw] ep $s0 -> $sb0 -> [o2_ep $e]" }
    lassign $best sb k; if {$k eq {}} { puts "O2SWAP $e no candidate"; break }
    lassign $k i pn q
    if {![o2_step "SWAP $i $pn<->$q" "o3_swap1 $i $pn $q" "o3_swap1 $i $pn $q" [list $i] {} [list o2_ep $e]]} break
  } }
}
# O2 e8m (MAIN 12/17 pre-approval): (1) fanout split on a launch flop Q net: one new BUF drives every Q load except the kept (critical) one;
# data-side ECO only, no flop cloning. Screened over BUF sizes pre-route, then o2_step (reroute, keep rule, conn guard). (2) capture-flop master swap
# = o2_flop_step with endpoint target (same 4 conditions as launch).
set ::o2splitn 0
proc o2_qloads {f keep} { set q [dbGet [lindex [dbGet -p [ip $f].instTerms.name $f/Q] 0].net]; set t {}
  foreach it [dbGet $q.instTerms] { set n [dbGet $it.name]; if {[dbGet $it.isInput] && [file dirname $n] ne $keep} {lappend t $n} }; return $t }
proc o2_split_add {terms cell nm} {
  set x 0; set y 0; foreach t $terms { lassign [lindex [dbGet [dbGet -p top.insts.instTerms.name $t].pt] 0] px py; set x [expr {$x+$px}]; set y [expr {$y+$py}] }
  set x [expr {$x/[llength $terms]}]; set y [expr {$y/[llength $terms]}]
  ecoAddRepeater -term $terms -cell $cell -name $nm -loc [list $x $y]
  dbSet [ip $nm].pStatus placed; lappend ::o2touched $nm
  # e8n: centroid slot blocked (U35708) and o2_room found no push -> nearest free slot within +-25 um
  if {![o3_free $nm [o3_box $nm]]} { if {[o2_near_free $nm]} { puts "O2SPLIT $nm moved to free slot [o3_box $nm]" } elseif {[string match O2SKW_* $nm] && [o2_near_free $nm 60.0 40]} { puts "O2SKEW $nm moved to wide free slot [o3_box $nm]" } }
}
proc o2_split_phase {f keep ep} {
  # e8m lesson: pre-route screen (ecoAddRepeater + ecoDeleteRepeater) leaves the Q net unrouted (r2r -0.010 -> -0.029), so no screen:
  # each BUF size goes straight through o2_step (route, extract, keep rule; undo deletes the BUF and reroutes the flop + loads).
  set terms [o2_qloads $f $keep]; if {![llength $terms]} { puts "O2SPLIT $f no other loads"; return 0 }
  foreach cell {BUFX4 BUFX2 BUFX6} {
    set nm O2SPLIT_[incr ::o2splitn]
    set insts [concat [list $f $nm] [lmap t $terms {file dirname $t}]]
    set do "set ::o2moved {}; catch {unset ::o2nat}; o2_split_add [list $terms] $cell $nm; if {!\[o2_room $nm\]} {error noroom}"
    set undo "if {\[dbGet -e \[dbGet -p top.insts.name $nm\].name\] ne {}} { ecoDeleteRepeater -inst $nm }; o2_unroom"
    set r [o2_step "SPLIT $f keep $keep $cell $nm" $do $undo "\[concat [list $insts] \[lmap k \$::o2moved {lindex \$k 0}\]\]" {} [list o2_ep $ep]]
    puts "O2SPLIT $f $cell [expr {$r?"KEPT":"UNDONE"}] r2r [r2rw] ep [o2_ep $ep]"; if {$r} {return 1} }
  return 0
}
if {[info exists ::env(O2SPLIT)]} { foreach sp $::env(O2SPLIT) { lassign [split $sp ,] f keep ep; o2_split_phase $f $keep $ep } }
if {[info exists ::env(O2CFLOPS)]} { foreach fm $::env(O2CFLOPS) { lassign [split $fm :] f m1; set ::o2fepT [list o2_ep $f/D]; o2_flop_step $f $m1; unset ::o2fepT } }
if {[info exists ::env(O2SWAP)] && $::env(O2SWAP)} { o2_swap_phase }
# O2 k8a (MAIN 12/17): ICG E sizing phase. O2ICGE=1 works every TLATNCA E endpoint below O2ICGT (default +0.010), worst first,
# same screen (pure what-if upsize of a data cell on the path, r2r WNS not worse) and the same o2_step keep rule / wall guards / drift stop.
proc o2_icge_phase {tgt} {
  set ep [get_pins -of [get_cells -hier -filter "ref_name=~TLATNCA*"] -filter "name==E"]; set eps {}
  foreach_in_collection p [report_timing -late -to $ep -max_paths 100 -nworst 1 -unique_pins -max_slack $tgt -collection] {
    set e [get_object_name [get_property $p capturing_point]]; if {[lsearch $eps $e] < 0} {lappend eps $e} }
  puts "O2ICGE endpoints [llength $eps] (< $tgt): [lrange $eps 0 19]"
  foreach e $eps { for {set rd 0} {$rd < 3} {incr rd} {
    if {$::o2steps >= $::o2cap} return
    set p [report_timing -late -to [get_pins $e] -max_paths 1 -collection]; set s0 [get_property $p slack]; if {$s0 >= $tgt} break
    set w0 [r2rw]; set best [list [o2_gscore $s0] {}]; set cells {}
    foreach_in_collection tp [get_property $p timing_points] { set c [get_object_name [get_cells -of_objects [get_property $tp pin]]]; if {[lsearch $cells $c] < 0} {lappend cells $c} }
    foreach c $cells {
      if {$c in $::o2done || [dbGet -e [dbGet -p top.insts.name $c].name] eq ""} continue
      set m0 [dbGet [ip $c].cell.name]; if {[o3_seq $m0] || [o3_clocky $c] || [string match "sram*" $m0] || [string match "TLAT*" $m0]} continue
      set m1 [o3_next $m0]; if {$m1 eq ""} { puts "O2ICGE nonext $e $c $m0"; continue }
      setEcoMode -batchMode false -LEQCheck false -honorDontTouch true -refinePlace false -updateTiming true
      if {[catch {ecoChangeCell -inst $c -cell $m1} err]} { setEcoMode -reset; puts "O2ICGE chgfail $e $c ($err)"; continue }
      set s1 [get_property [report_timing -late -to [get_pins $e] -max_paths 1 -collection] slack]; set w1 [r2rw]; set g1 [o2_gscore $s1]
      ecoChangeCell -inst $c -cell $m0; setEcoMode -reset
      puts "O2ICGE screen $e $c $m0->$m1 ep $s0 -> $s1 wns $w0 -> $w1"
      if {$g1 > [lindex $best 0] + $::o2scr && ($::o2gapmode || $w1 >= $w0 - 0.0005)} { set best [list $g1 [list $c $m1]] } }
    lassign $best sb k; if {$k eq {}} { puts "O2ICGE $e no candidate"; break }
    lassign $k c m1
    if {![o2_size_step $c $m1 [list o2_ep $e]]} { lappend ::o2done $c; continue }
  } }
  puts "O2ICGE done icgE [icge]"
}
if {![info exists ::o2done]} { set ::o2done {} }
if {[info exists ::env(O2ICGE)] && $::env(O2ICGE)} { o2_icge_phase [expr {[info exists ::env(O2ICGT)] ? $::env(O2ICGT) : 0.010}] }
# O2 12/17 13:3x (user long-term clock-tree authorization via MAIN): per-sink capture CK delay (useful skew).
# For capture flop f on leaf net n: insert one O2SKW_k cell (CLKBUF/BUF/DLY) between n and f/CK only (f stays under the same leaf and
# gating root, other sinks unchanged), placed at the nearest free slot, route n + the new CK net, extract, measure. Candidates in O2SKEWCELLS
# order (smallest delay first); first KEEP wins. Guards: f own D/SI/RN/SN/E hold (floor +0.010), f launch slack fromCK (floor +0.003),
# other sinks of n |CK delta| <= 1 ps; plus the o2_step keep rule (O2RELAX) and walls. Forbidden: SRAM CLK, ICG/latch sinks here, set_clock_latency.
# O2 12/17: start above any O2SKW_/O2SKN_ already in the base DB (s4b reused O2SKW_8, the failed add's undo deleted the s3 cell -> 4 opens)
set ::o2skn 0
foreach o2x [concat [dbGet -e top.insts.name O2SKW_*] [dbGet -e top.nets.name O2SKN_*]] { if {[regexp {_(\d+)$} $o2x - o2k] && $o2k > $::o2skn} { set ::o2skn $o2k } }
puts "O2SKEW counter starts after $::o2skn"
proc o2_sknext {} { while 1 { set k [incr ::o2skn]; if {[dbGet -e [dbGet -p top.insts.name O2SKW_$k].name] eq "" && [dbGet -e [dbGet -p top.nets.name O2SKN_$k].name] eq ""} { return $k } } }
proc o2_cknet {f} { dbGet [lindex [dbGet -p [ip $f].instTerms.name $f/CK] 0].net.name }
proc o2_ckarr {p} { get_property [get_pins $p] arrival_max_rise }
proc o2_skguard {f n} {
  set own {}; foreach dp [list $f/D $f/SI $f/RN $f/SN $f/E] { if {[dbGet -e [lindex [dbGet -p [ip $f].instTerms.name $dp] 0].name] ne ""} {lappend own $dp} }
  set ho [o2_hold_of $own]; set fc [o2_fep $f]
  set dmax 0; foreach it [dbGet [dbGet -p top.nets.name $n].instTerms] { if {![dbGet $it.isInput]} continue; set p [dbGet $it.name]; if {[string match O2SKW_* [file dirname $p]] || [file dirname $p] eq $f} continue
    set a [o2_ckarr $p]; if {[info exists ::o2sk0($p)]} { set dd [expr {abs($a-$::o2sk0($p))}]; if {$dd > $dmax} {set dmax $dd} } else { set ::o2sk0($p) $a } }
  puts "O2SKEW meas $f ck [format %.4f [o2_ckarr $f/CK]] D [format %+.4f [o2_ep $f/D]] fromCK [format %+.4f $fc] ownhold [format %+.4f $ho] othersD [format %.4f $dmax] holdWNS [format %+.4f [get_property [report_timing -early -max_paths 1 -collection] slack]] low [format %.4f [low]]"
  list [list ownhold $ho 0.010] [list fromCK $fc 0.003] [list othersCK [expr {-$dmax}] -0.001]
}
proc o2_skew_step {f} {
  set m [dbGet [ip $f].cell.name]; if {![o3_seq $m] || [string match sram* $m] || [string match TLAT* $m]} { puts "O2SKEW $f REFUSED ($m)"; return 0 }
  set n [o2_cknet $f]; set drv {}; foreach it [dbGet [dbGet -p top.nets.name $n].instTerms] { if {[dbGet $it.isOutput]} { set drv [dbGet $it.inst.name] } }
  set s0 [o2_ep $f/D]; set need [expr {$::o2tgt - $s0}]; if {$need <= 0} { puts "O2SKEW $f slack $s0 >= tgt, skip"; return 0 }
  puts "O2SKEW $f [dbGet [ip $f].cell.name] leaf $n driver $drv D $s0 need [format %.4f $need] (tgt $::o2tgt) ck0 [format %.4f [o2_ckarr $f/CK]]"
  array unset ::o2sk0; set ::o2guard [list o2_skguard $f $n]
  set cells [expr {[info exists ::env(O2SKEWCELLS)] ? $::env(O2SKEWCELLS) : "CLKBUFX2 CLKBUFX3 CLKBUFX4 BUFX2 CLKBUFX6 CLKBUFX8"}]
  set r 0
  foreach cell $cells {
    set nm O2SKW_[o2_sknext]
    set do "set ::o2moved {}; catch {unset ::o2nat}; o2_split_add [list [list $f/CK]] $cell $nm; if {!\[o2_room $nm\]} {error noroom}; w3route \[list $n \[o2_cknet $f\]\]; puts \"O2SKEW $nm $cell at \[o3_box $nm\] newnet \[o2_cknet $f\]\""
    set undo "if {\[dbGet -e \[dbGet -p top.insts.name $nm\].name\] ne {}} { ecoDeleteRepeater -inst $nm }; o2_unroom; w3route [list [list $n]]"
    set r [o2_step "SKEW $f $cell $nm" $do $undo "\[concat [list [list $f $nm]] \[lmap k \$::o2moved {lindex \$k 0}\]\]" {} [list o2_ep $f/D]]
    puts "O2SKEW $f $cell $nm [expr {$r?"KEPT":"UNDONE"}] D [format %+.4f [o2_ep $f/D]] ck [format %.4f [o2_ckarr $f/CK]] r2r [r2rw]"
    if {$r} break
    if {$::o2steps >= $::o2cap} break
  }
  set ::o2guard {}; return $r
}
# O2 s1 lesson: a buffer between the leaf and f/CK adds 150-170 ps (need ~10 ps). O2SKEWMODE=sib (needs MAIN ruling): sibling tap = a small
# CLKINV O2SKW_k driven from the leaf INV's input net (same polarity, same gating root), driving only f/CK through new net O2SKN_k.
# Delta = new INV delay - leaf INV delay (+ wire), tuned by size. Refused if the parent net driver is FE_USK* or f is not a plain flop.
proc o2_sib_do {f n pn cell nm nn} {
  lassign [lrange [o3_box $f] 0 1] x y
  addInst -cell $cell -inst $nm -loc [list $x $y]; dbSet [ip $nm].pStatus placed; lappend ::o2touched $nm
  if {![o3_free $nm [o3_box $nm]]} { if {![o2_near_free $nm] && ![o2_near_free $nm 60.0 40]} { error "sib: no slot for $nm" } }
  addNet $nn; attachTerm $nm A $pn; attachTerm $nm Y $nn; detachTerm $f CK; attachTerm $f CK $nn
  w3route [list $n $pn $nn]
  puts "O2SKEW $nm $cell sib at [o3_box $nm] from $pn net $nn"
}
proc o2_sib_undo {f n pn nm nn} {
  if {[dbGet -e [dbGet -p top.insts.name $nm].name] ne {}} { detachTerm $f CK; attachTerm $f CK $n; catch {editDelete -net $nn}; deleteInst $nm; catch {deleteNet $nn} }
  w3route [list $n $pn]
}
proc o2_skew_sib {f {mode C}} {
  set m [dbGet [ip $f].cell.name]; if {![o3_seq $m] || [string match sram* $m] || [string match TLAT* $m]} { puts "O2SKEW $f REFUSED ($m)"; return 0 }
  set n [o2_cknet $f]; set drv {}; foreach it [dbGet [dbGet -p top.nets.name $n].instTerms] { if {[dbGet $it.isOutput]} { set drv [dbGet $it.inst.name] } }
  if {![regexp {INV} [dbGet [ip $drv].cell.name]]} { puts "O2SKEW $f REFUSED leaf driver $drv not an INV"; return 0 }
  set pn [dbGet [lindex [dbGet -p [ip $drv].instTerms.name $drv/A] 0].net.name]; set pd {}
  foreach it [dbGet [dbGet -p top.nets.name $pn].instTerms] { if {[dbGet $it.isOutput]} { set pd [dbGet $it.inst.name] } }
  if {[regexp {^(FE_USK|CTS_csk)} $pd] || [regexp {^(FE_USK|CTS_csk)} $drv] || [regexp {^(FE_USK|CTS_csk)} $pn]} { puts "O2SKEW $f REFUSED FE_USK/CTS_csk parent ($pn $pd / $drv)"; return 0 }
  # MAIN: no SRAM CLK branch anywhere under the parent net (one level of branches below pn)
  foreach it [dbGet [dbGet -p top.nets.name $pn].instTerms] { if {![dbGet $it.isInput]} continue; set i [dbGet $it.inst.name]; if {[string match sram* [dbGet [ip $i].cell.name]]} { puts "O2SKEW $f REFUSED SRAM on parent"; return 0 }
    foreach it2 [dbGet [ip $i].instTerms] { if {![dbGet $it2.isOutput]} continue; foreach x [dbGet [dbGet $it2.net].instTerms] { if {[string match sram* [dbGet $x.inst.cell.name]]} { puts "O2SKEW $f REFUSED SRAM CLK branch under $pn ($i)"; return 0 } } } }
  set tg [expr {$mode eq "L" ? [list o2_fep $f] : [list o2_ep $f/D]}]
  set s0 [uplevel #0 $tg]; set need [expr {$::o2tgt - $s0}]; if {$need <= 0} { puts "O2SKEW $f ($mode) slack $s0 >= tgt, skip"; return 0 }
  puts "O2SKEW $f mode $mode sib leaf $n ($drv) parent $pn ($pd) D $s0 need [format %.4f $need] ck0 [format %.4f [o2_ckarr $f/CK]]"
  array unset ::o2sk0; set ::o2guard [list o2_skguard_sib $f $n $pn $mode]
  set cells [expr {[info exists ::env(O2SKEWCELLSSIB)] ? $::env(O2SKEWCELLSSIB) : ($mode eq "L" ? "CLKINVX1 CLKINVX2 CLKINVX3 CLKINVX4" : "CLKINVX2 CLKINVX3 CLKINVX1 CLKINVX4")}]
  set r 0
  foreach cell $cells { set k [o2_sknext]; set nm O2SKW_$k; set nn O2SKN_$k
    set r [o2_step "SKEWSIB $f $cell $nm" "set ::o2moved {}; o2_sib_do $f $n $pn $cell $nm $nn" "o2_sib_undo $f $n $pn $nm $nn" [list $f $nm] {} $tg]
    puts "O2SKEW $f $cell $nm [expr {$r?"KEPT":"UNDONE"}] fromCK [format %+.4f [o2_fep $f]] D [format %+.4f [o2_ep $f/D]] ck [format %.4f [o2_ckarr $f/CK]] r2r [r2rw]"
    if {$r || $::o2steps >= $::o2cap} break }
  set ::o2guard {}; return $r
}
proc o2_skguard_sib {f n pn {mode C}} {
  # MAIN 12/17 ruling: sibling branches/leaf others |CK delta| <= 10 ps; real gate = global STA (r2r/tns/n via keep rule, hold WNS >= +0.050,
  # walls, low >= 0.890) + sims. mode L (launch earlier): f own D setup >= +0.003 and f fanout hold >= +0.050 replace ownhold/fromCK.
  set g [o2_skguard $f $n]
  set dmax 0; foreach it [dbGet [dbGet -p top.nets.name $pn].instTerms] { if {![dbGet $it.isInput]} continue; set i [dbGet $it.inst.name]; if {[string match O2SKW_* $i]} continue
    foreach it2 [dbGet [ip $i].instTerms] { if {![dbGet $it2.isOutput]} continue; foreach x [dbGet [dbGet $it2.net].instTerms] { if {![dbGet $x.isInput]} continue; set p [dbGet $x.name]; if {[file dirname $p] eq $f} continue
      set a [o2_ckarr $p]; if {[info exists ::o2sk0(P$p)]} { set dd [expr {abs($a-$::o2sk0(P$p))}]; if {$dd > $dmax} {set dmax $dd} } else { set ::o2sk0(P$p) $a } } } }
  set hw [get_property [report_timing -early -max_paths 1 -collection] slack]; set lo [low]
  set c [report_timing -early -from [get_pins $f/CK] -max_paths 1 -collection]; set fh [expr {[sizeof_collection $c] ? [get_property $c slack] : 9}]
  puts "O2SKEW sib($mode) parentbranch maxD [format %.4f $dmax] holdWNS [format %+.4f $hw] fanouthold [format %+.4f $fh] ownD [format %+.4f [o2_ep $f/D]] low [format %.4f $lo]"
  set out {}
  foreach x $g { lassign $x nm v fl
    if {$nm eq "othersCK"} { lappend out [list othersCK $v -0.010]; continue }
    if {$mode eq "L" && $nm eq "fromCK"} continue
    lappend out $x }
  lappend out [list branchCK [expr {-$dmax}] -0.010] [list holdWNS $hw 0.050] [list low $lo 0.890]
  if {$mode eq "L"} { lappend out [list ownD [o2_ep $f/D] 0.003] [list fanouthold $fh 0.050] }
  return $out
}
proc o2_skew_auto {} { set sk {}; foreach_in_collection p [report_timing -late -from [all_registers] -to [all_registers] -max_paths 300 -nworst 1 -unique_pins -max_slack $::o2tgt -collection] {
    set e [get_object_name [get_property $p capturing_point]]; set f [file dirname $e]; if {[string match "G_*u_*" $e] || [file tail $e] ne "D" || [lsearch $sk $f] >= 0} continue; lappend sk $f }
  return $sk }
proc o2_skew_one {fe} { lassign [split $fe :] f mm; if {$mm eq "L"} { o2_skew_sib $f L; return } elseif {$mm eq "S"} { o2_skew_sib $f C; return } elseif {$mm eq "B"} { o2_skew_step $f; return }
  set md [expr {[info exists ::env(O2SKEWMODE)] ? $::env(O2SKEWMODE) : ""}]; if {$md eq "sib"} { o2_skew_sib $f C } elseif {$md eq "sibL"} { o2_skew_sib $f L } else { o2_skew_step $f } }
if {[info exists ::env(O2SKEW)]} {
  # entries: flop (mode from O2SKEWMODE) or flop:L (launch-earlier sibling) / flop:S (capture sibling) / flop:B (capture buffer); "auto" anywhere =
  # after all named entries, every capture flop < O2TGT (list computed after the named entries are applied)
  set sk $::env(O2SKEW); set doauto [expr {[lsearch -exact $sk auto] >= 0}]; set named [lsearch -all -inline -not -exact $sk auto]
  puts "O2SKEW named [llength $named]: $named auto $doauto"
  foreach fe $named { if {$::o2steps >= $::o2cap} break; o2_skew_one $fe }
  if {$doauto} { set al [o2_skew_auto]; puts "O2SKEW auto flops [llength $al]: $al"; foreach fe $al { if {$::o2steps >= $::o2cap} break; o2_skew_one $fe } }
}
# MAIN 12/17 (Astra a1f06514) single-pin CK re-tap: move f/CK to an existing leaf net under the same gating root with the same inversion
# parity, mean sink arrival dArr in [lo, hi] (ns) vs f/CK now, driver within O2RTD um (default 80), driver not FE_USK*/CTS_csk*, no SRAM sink.
# Guards: f own hold >= +0.010, fromCK (downstream setup) >= +0.003, old/new leaf other sinks |dCK| <= 10 ps, hold WNS >= +0.050, low >= 0.890.
# Kept re-taps print "O2RETAP KEPT f old new" (clock_skew.py declares both nets).
proc o2_ckroot {drv} { set inv 0; set i $drv; set root top
  for {set k 0} {$k < 40} {incr k} { set m [dbGet [ip $i].cell.name]
    if {[string match TLATNCA* $m]} { set root $i; break }
    if {[regexp {INV} $m]} { incr inv }
    set in [lindex [dbGet -p [ip $i].instTerms.isInput 1] 0]; if {$in eq ""} break
    set un [dbGet -e $in.net]; if {$un eq "" || $un eq "0x0"} break
    set nx {}; foreach it [dbGet $un.instTerms] { if {[dbGet $it.isOutput]} { set nx [dbGet $it.inst.name] } }; if {$nx eq {}} { set root PORT; break }; set i $nx }
  list $root [expr {$inv % 2}] }
proc o2_netdrv {n} { foreach it [dbGet [dbGet -p top.nets.name $n].instTerms] { if {[dbGet $it.isOutput]} { return [dbGet $it.inst.name] } }; return {} }
proc o2_cksinks {n} { set s {}; foreach it [dbGet [dbGet -p top.nets.name $n].instTerms] { if {[dbGet $it.isInput]} { lappend s [dbGet $it.name] } }; return $s }
proc o2_retap_cands {f lo hi} {
  set n [o2_cknet $f]; set d0 [o2_netdrv $n]; lassign [o2_ckroot $d0] r0 p0; lassign [o3_box $f] fx fy; set a0 [o2_ckarr $f/CK]
  set rd [expr {[info exists ::env(O2RTD)] ? $::env(O2RTD) : 80.0}]; set out {}
  foreach it [dbQuery -areas [list [expr {$fx-$rd}] [expr {$fy-$rd}] [expr {$fx+$rd}] [expr {$fy+$rd}]] -objType inst] { set d [dbGet $it.name]; set m [dbGet $it.cell.name]
    if {$d eq $d0 || ![regexp {^CLK(INV|BUF)} $m] || [regexp {^(FE_USK|CTS_csk|O2SKW_)} $d]} continue
    set y [lindex [dbGet -p [ip $d].instTerms.isOutput 1] 0]; if {$y eq ""} continue; set nn [dbGet -e $y.net.name]; if {$nn eq "" || $nn eq "0x0"} continue
    set sk [o2_cksinks $nn]; if {![llength $sk]} continue; set ok 1; set a {}
    foreach p $sk { set i [file dirname $p]; set im [dbGet [ip $i].cell.name]; if {[string match sram* $im] || [file tail $p] ne "CK"} {set ok 0; break}; lappend a [o2_ckarr $p] }
    if {!$ok} continue
    lassign [o3_box $d] dx dy; set dist [expr {abs($dx-$fx)+abs($dy-$fy)}]; if {$dist > $rd} continue
    set da [expr {([join $a +])/[llength $a] - $a0}]; if {$da < $lo || $da > $hi} continue
    lassign [o2_ckroot $d] r1 p1; if {$r1 ne $r0 || $p1 != $p0} continue
    lappend out [list $dist $nn $d $da [llength $sk]] }
  lsort -real -index 0 $out }
proc o2_skguard_rt {f n nn} {
  set g [o2_skguard $f $n]; set dmax 0
  foreach p [o2_cksinks $nn] { if {[file dirname $p] eq $f} continue; set a [o2_ckarr $p]; if {[info exists ::o2sk0(N$p)]} { set dd [expr {abs($a-$::o2sk0(N$p))}]; if {$dd > $dmax} {set dmax $dd} } else { set ::o2sk0(N$p) $a } }
  set hw [get_property [report_timing -early -max_paths 1 -collection] slack]; set lo [low]
  set out {}; foreach x $g { lassign $x nm v fl; if {$nm eq "othersCK"} { lappend out [list othersCK $v -0.010] } else { lappend out $x } }
  lappend out [list newleafCK [expr {-$dmax}] -0.010] [list holdWNS $hw 0.050] [list low $lo 0.890] }
proc o2_retap {f lo hi} {
  set n [o2_cknet $f]; set cs [o2_retap_cands $f $lo $hi]
  puts "O2SKEW retap $f leaf $n window [format %.3f $lo]..[format %.3f $hi] cands [llength $cs]: [lrange $cs 0 4]"
  set r 0
  foreach c [lrange $cs 0 2] { lassign $c dist nn d da ns
    puts "O2SKEW retap try $f leaf $nn ($d) dArr [format %+.4f $da] dist [format %.1f $dist] nsinks $ns"
    array unset ::o2sk0; set ::o2guard [list o2_skguard_rt $f $n $nn]
    set r [o2_step "RETAP $f $n -> $nn" "detachTerm $f CK; attachTerm $f CK $nn; w3route [list [list $n $nn]]" "detachTerm $f CK; attachTerm $f CK $n; w3route [list [list $n $nn]]" [list $f] {} [list o2_ep $f/D]]
    set ::o2guard {}
    if {$r} { puts "O2RETAP KEPT $f $n $nn"; break }
    if {$::o2steps >= $::o2cap} break }
  return $r }
# O2PLAN (Astra a1f06514): ordered items, stop when O2PLANTGT (endpoint pin) reaches O2TGT. Items:
#   size:INST:MASTER   (guards O2PLANGUARD "pin:floor ..." via o2_ep)   retap:FLOP:LO:HI (ns)   sibL:FLOP   swap:EP (O2SWAP screen on one endpoint)
proc o2_planguard {} { set out {}; if {[info exists ::env(O2PLANGUARD)]} { foreach g $::env(O2PLANGUARD) { lassign [split $g :] p fl; lappend out [list $p [o2_ep $p] $fl] } }; return $out }
if {[info exists ::env(O2PLAN)] && $::env(O2PLAN) ne ""} {
  set pt $::env(O2PLANTGT)
  foreach it $::env(O2PLAN) { if {$::o2steps >= $::o2cap} break
    set s0 [o2_ep $pt]; puts "O2PLAN $it: $pt slack [format %+.4f $s0]"; if {$s0 >= $::o2tgt} { puts "O2PLAN target reached"; break }
    set f [split $it :]
    switch -- [lindex $f 0] {
      size { set ::o2guard o2_planguard; set r [o2_size_step [lindex $f 1] [lindex $f 2] [list o2_ep $pt]]; set ::o2guard {} }
      retap { o2_retap [lindex $f 1] [lindex $f 2] [lindex $f 3] }
      sibL { o2_skew_sib [lindex $f 1] L }
      swap { if {[info procs o2_swap_ep] ne ""} { o2_swap_ep [lindex $f 1] } else { puts "O2PLAN swap: no o2_swap_ep" } }
      default { puts "O2PLAN unknown item $it" } } }
  puts "O2PLAN end: $pt slack [format %+.4f [o2_ep $pt]]"
}
# O2 12/17 (MAIN, external consult): batch mode. O2BATCH=N (6-10): per round pick N pre-screened single upsizes on distinct endpoints whose
# cells are >= O2BATCHD um apart (default 40, proxy for not sharing upstream), apply all, legalize each (o2_room), route all touched nets once,
# extract, measure; keep/undo the whole batch with the o2_step rule (target = global tns, must gain >= 1.5 ps; O2RELAX applies).
# Before each batch a no-change control route of the same nets (delete + reroute) measures the noise floor (O2BATCH control ... lines).
proc o2_bnets {cells} { set nn {}; foreach i $cells { dict for {pin n} [mp $i] { if {![dbGet [dbGet -p top.nets.name $n].isClock]} {lappend nn $n} } }; lsort -unique $nn }
proc o2_bpick {n d} {
  set eps {}; foreach_in_collection p [report_timing -late -from [all_registers] -to [all_registers] -max_paths 300 -nworst 1 -unique_pins -max_slack $::o2tgt -collection] {
    set e [get_object_name [get_property $p capturing_point]]; if {[string match "G_*u_*" $e] || [lsearch $eps $e] >= 0} continue; lappend eps $e }
  set pick {}
  foreach e $eps { if {[llength $pick] >= $n} break
    set p [report_timing -late -to [get_pins $e] -max_paths 1 -collection]; set s0 [get_property $p slack]; set w0 [r2rw]; set best [list [o2_gscore $s0] {}]
    foreach_in_collection tp [get_property $p timing_points] { set c [get_object_name [get_cells -of_objects [get_property $tp pin]]]
      if {$c in $::o2done || [lsearch -index 0 $pick $c] >= 0 || [dbGet -e [dbGet -p top.insts.name $c].name] eq ""} continue
      set m0 [dbGet [ip $c].cell.name]; if {[o3_seq $m0] || [o3_clocky $c] || [string match "sram*" $m0]} continue
      set m1 [o3_next $m0]; if {$m1 eq ""} continue
      lassign [o3_box $c] cx cy; set far 1; foreach q $pick { lassign [o3_box [lindex $q 0]] qx qy; if {abs($qx-$cx)+abs($qy-$cy) < $d} {set far 0} }; if {!$far} continue
      setEcoMode -batchMode false -LEQCheck false -honorDontTouch true -refinePlace false -updateTiming true
      if {[catch {ecoChangeCell -inst $c -cell $m1}]} { setEcoMode -reset; continue }
      set s1 [get_property [report_timing -late -to [get_pins $e] -max_paths 1 -collection] slack]; set w1 [r2rw]; set g1 [o2_gscore $s1]; ecoChangeCell -inst $c -cell $m0; setEcoMode -reset
      if {$g1 > [lindex $best 0] + $::o2scr && ($::o2gapmode || $w1 >= $w0 - 0.0005)} { set best [list $g1 [list $c $m0 $m1 $e]] } }
    lassign $best sb k; if {$k ne {}} { lappend pick $k; puts "O2BATCH pick [llength $pick] $k ep $s0 -> $sb" } }
  return $pick
}
proc o2_bdo {pick} { set ::o2moved {}; set ::o2bapplied {}
  # O2 12/17 kb1 fix: each pick gets its own ::o2moved so a failing pick's o2_unroom (inside o2_room/o2_slide) only reverts its own moves,
  # not the neighbours already moved for earlier picks (kb1: place X, CTS_474 M1 short to U30559, 2 overlaps after undo)
  foreach k $pick { lassign $k c m0 m1 e; lassign [lrange [o3_box $c] 0 1] x0 y0; set o0 [dbGet [ip $c].orient]
    set saved $::o2moved; set ::o2moved {}
    set ::o2nat [list $m0 $m1]; ecoChangeCell -inst $c -cell $m1
    if {[catch {o2_room $c} ok] || !$ok} { o2_unroom; dbSet [ip $c].pStatus placed; ecoChangeCell -inst $c -cell $m0; o2_pi $c $x0 $y0 $o0; dbSet [ip $c].pStatus placed; set ::o2moved $saved; puts "O2BATCH noroom $c (not applied)"; continue }
    set ::o2moved [concat $saved $::o2moved]
    lappend ::o2bapplied [list $c $m0 $x0 $y0 $o0] }
  puts "O2BATCH applied [llength $::o2bapplied]: [lmap k $::o2bapplied {lindex $k 0}] moved [llength $::o2moved]"
  if {![llength $::o2bapplied]} { error "batch: nothing applied" } }
proc o2_bundo {} { foreach k [lreverse $::o2bapplied] { lassign $k c m0 x0 y0 o0; dbSet [ip $c].pStatus placed; ecoChangeCell -inst $c -cell $m0; o2_pi $c $x0 $y0 $o0; dbSet [ip $c].pStatus placed }; o2_unroom
  set ov 0; foreach k $::o2bapplied { if {![o3_free [lindex $k 0] [o3_box [lindex $k 0]]]} { incr ov; puts "O2BATCH undo overlap [lindex $k 0]" } }; puts "O2BATCH undo restored [llength $::o2bapplied] overlaps $ov" }
if {[info exists ::env(O2BATCH)] && $::env(O2BATCH) > 0} {
  set bn $::env(O2BATCH); set bd [expr {[info exists ::env(O2BATCHD)] ? $::env(O2BATCHD) : 40.0}]; set br [expr {[info exists ::env(O2BATCHR)] ? $::env(O2BATCHR) : 4}]
  for {set r 1} {$r <= $br} {incr r} { if {$::o2steps >= $::o2cap} break
    set pick [o2_bpick $bn $bd]; if {![llength $pick]} { puts "O2BATCH round $r no picks"; break }
    set cells [lmap k $pick {lindex $k 0}]; set nets [o2_bnets $cells]
    set mb [o2_m]; set eb [lmap k $pick {o2_ep [lindex $k 3]}]
    foreach nn $nets { catch {editDelete -net $nn} }; w3route $nets; extractRC; set cc [o2_conn]; if {$cc > 0} { o2_connfix }
    set mc [o2_m]; set ec [lmap k $pick {o2_ep [lindex $k 3]}]
    puts "O2BATCH control round $r nets [llength $nets] | [o2_fmt $mb] -> [o2_fmt $mc] | eps $eb -> $ec"
    set r1 [o2_step "BATCH r$r [llength $pick]: $cells" "o2_bdo [list $pick]" "o2_bundo" "\[concat [list $cells] \[lmap k \$::o2moved {lindex \$k 0}\]\]" {} {lindex [o2_m] 1}]
    puts "O2BATCH round $r [expr {$r1?"KEPT":"UNDONE"}] eps [lmap k $pick {o2_ep [lindex $k 3]}]"
    if {!$r1} { foreach c $cells { lappend ::o2done $c } } }
}
if {[info exists ::env(O2NOR2R)] && $::env(O2NOR2R)} { set ::o2cap $::o2steps; puts "O2NOR2R: r2r sizing loop skipped" }
set eps {}
foreach_in_collection p [report_timing -late -from [all_registers] -to [all_registers] -max_paths 200 -nworst 1 -unique_pins -max_slack $::o2tgt -collection] {
  set e [get_object_name [get_property $p capturing_point]]; if {[string match "G_*u_*" $e]} continue; if {[lsearch $eps $e] < 0} {lappend eps $e} }
# MAIN 12/17 sim-driven: O2EPS = sim first-fail endpoints (pins, e.g. sR_r_reg_5__9_/D) sized first to >= O2TGT; O2EPSONLY=1 -> only those
if {[info exists ::env(O2EPS)] && $::env(O2EPS) ne ""} { set ex $::env(O2EPS)
  foreach e $ex { foreach_in_collection p [report_timing -late -to [get_pins $e] -max_paths 3 -nworst 3 -collection] { puts "O2EPS start $e slack [format %+.4f [get_property $p slack]] from [get_object_name [get_property $p launching_point]]" } }
  if {[info exists ::env(O2EPSONLY)] && $::env(O2EPSONLY)} { set eps $ex } else { set eps [concat $ex [lmap e $eps {expr {$e in $ex ? [continue] : $e}}]] } }
puts "O2S6 endpoints [llength $eps]: [lrange $eps 0 19]"
set ::o2done {}
foreach e $eps { for {set rd 0} {$rd < 3} {incr rd} {
  if {$::o2steps >= $::o2cap} break
  set p [report_timing -late -to [get_pins $e] -max_paths 1 -collection]; set s0 [get_property $p slack]; if {$s0 >= $::o2tgt} break
  set w0 [r2rw]; set best [list [o2_gscore $s0] {}]
  set cells {}
  foreach_in_collection tp [get_property $p timing_points] { set c [get_object_name [get_cells -of_objects [get_property $tp pin]]]; if {[lsearch $cells $c] < 0} {lappend cells $c} }
  foreach c $cells {
    if {$c in $::o2done || [dbGet -e [dbGet -p top.insts.name $c].name] eq ""} continue
    set m0 [dbGet [ip $c].cell.name]; if {[o3_seq $m0] || [o3_clocky $c] || [string match "sram*" $m0]} continue
    set m1 [o3_next $m0]; if {$m1 eq ""} { puts "O2S6 nonext $e $c $m0"; continue }
    # e8d: screen is a pure timing what-if (overlap allowed, nothing moved); room/slide only in the real step (e8c: screen moves broke routing)
    setEcoMode -batchMode false -LEQCheck false -honorDontTouch true -refinePlace false -updateTiming true
    if {[catch {ecoChangeCell -inst $c -cell $m1} err]} { setEcoMode -reset; puts "O2S6 chgfail $e $c ($err)"; continue }
    set s1 [get_property [report_timing -late -to [get_pins $e] -max_paths 1 -collection] slack]; set w1 [r2rw]; set g1 [o2_gscore $s1]
    ecoChangeCell -inst $c -cell $m0; setEcoMode -reset
    puts "O2S6 screen $e $c $m0->$m1 ep $s0 -> $s1 wns $w0 -> $w1"
    if {$g1 > [lindex $best 0] + $::o2scr && ($::o2gapmode || $w1 >= $w0 - 0.0005)} { set best [list $g1 [list $c $m1]] }
  }
  lassign $best sb k
  if {$k eq {}} { puts "O2S6 $e no candidate"; break }
  lassign $k c m1
  if {![o2_size_step $c $m1 [list o2_ep $e]]} { lappend ::o2done $c; continue }
} }
# --- later steps (O3 SRAM->iqr fixes) go in steps6b.tcl if present
if {[file exists steps6b.tcl]} { source steps6b.tcl }
puts "O2S6 kept [llength $::o2kept]: $::o2kept"
if {$::o2gapmode} { set Gf [o2_gap]; puts "O2GAP FINAL G [format %.4f $Gf] best [format %.4f $::o2gapbest] [expr {$Gf > $::o2gapbest + $::o2gapeps ? {WORSE than DBS/best_gap.dat} : {at best}}]" }
puts "O3 VERIFIED [o2_fmt [o2_m]] icgE [icge] tbout [tbo] low [low]"

# O2 e4: DRC repair after the touched-net ECO route (e1/e2: upsized/moved pins short with unselected nets' M1 wires)
# k8c: dbGet top.markers kept 1 non-DRC marker ("No DRC violations were found") -> loop ran global fix_drc twice; count report violations instead
proc o2_drcn {} { verify_drc -limit 10000 -report out/o2_drc.rpt > /dev/null; set fh [open out/o2_drc.rpt]; set n [llength [regexp -all -inline -line {^\S+: \(} [read $fh]]]; close $fh; return $n }
for {set k 0} {$k < 3} {incr k} {
  set nd [o2_drcn]; puts "O2DRC pass $k markers $nd"
  if {$nd == 0} break
  # k8c: ecoRoute -fix_drc / detailRoute -fix_drc is global and rerouted clock net CTS_52 (clock_routes diff). Only marker nets that are not
  # clock nets (O2SKW_ CK nets excepted) are deleted and rerouted; markers on clock nets stay visible to the gate.
  set nets {}; set cks {}
  foreach l [split [read [set fh [open out/o2_drc.rpt]]] \n] { foreach {- n} [regexp -all -inline {Net (\S+)} $l] { set np [dbGet -e -p top.nets.name [string map {[ \\[ ] \\]} $n]]; if {$np eq ""} continue
      set sk 0; foreach it [dbGet $np.instTerms] { if {[string match O2SKW_* [dbGet $it.inst.name]]} {set sk 1} }
      if {![dbGet $np.isClock] || $sk} {lappend nets $n} else {lappend cks $n} } }
  close $fh; set nets [lsort -unique $nets]
  puts "O2DRC marker nets [llength $nets]: [lrange $nets 0 9]; clock-net markers left alone: [lsort -unique $cks]"
  if {[llength $nets]} { foreach nn $nets { catch {editDelete -net $nn} }; w3route $nets } else break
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

