# E1 v23.2 copy of eco8.tcl (+O2EXCL)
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
# E1 12/20: hold floor for skew guards in guide terms (guide SDC hold unc 0; APR SDC 0.100) -> use >= 0.110 (e9b)
set ::o2hfl [expr {[info exists ::env(O2HOLDFLOOR)] ? $::env(O2HOLDFLOOR) : 0.050}]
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
# E1 12/20: never delete the DB the in-memory design was restored from (its libs/mmmc are referenced; e8j3 3rd reload lost fast.lib) ->
# each save goes to a new DBS/o2cur<k>.dat (15 MB each), reload uses the latest
set ::o2rk 0; set ::o2rcur ""
proc o2_rsave {} { if {!$::o2reload} return; incr ::o2rk; set ::o2rcur DBS/o2cur$::o2rk.dat; saveDesign $::o2rcur; puts "O2RELOAD saved step $::o2steps -> $::o2rcur" }
proc o2_reload {} {
  # E1 12/20: Innovus 25.1 saveDesign DBS/o2cur.dat writes a pointer file + DBS/o2cur.dat.dat dir; restoreDesign needs the dir
  set rd $::o2rcur; if {![file isdirectory $rd] && [file isdirectory $rd.dat]} { set rd $rd.dat }
  # E1 12/20: 25.1 refuses a 2nd restoreDesign (IMPIMEX-7031); free the in-memory design first, else allow it via the global
  if {[catch {freeDesign} e]} { puts "O2RELOAD freeDesign failed: $e" }
  if {[catch {restoreDesign $rd SCE} e]} { puts "O2RELOAD restore retry with restore_db_stop_at_design_in_memory 0: $e"; set_global restore_db_stop_at_design_in_memory 0; restoreDesign $rd SCE }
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
# v6 12/22 what-if screen (no save, no export): clock-cell sizes and launch/capture skew room, from the s2_97 DB.
proc o2_ep {e} { get_property [report_timing -late -to [get_pins $e] -max_paths 1 -collection] slack }
proc o2_fep {f} { get_property [report_timing -late -from [get_pins $f/CK] -max_paths 1 -collection] slack }
proc eh {p} { get_property [report_timing -early -to [get_pins $p] -max_paths 1 -collection] slack }
proc lowof {s} { set c [get_pins $s/CLK]; expr {$::curper + [get_property $c arrival_max_rise] - [get_property $c arrival_max_fall]} }
proc wdrv {n} { foreach it [dbGet [dbGet -p top.nets.name $n].instTerms] { if {[dbGet $it.isOutput]} { return [dbGet $it.inst.name] } }; return PORT }
proc innet {i} { dbGet [lindex [dbGet -p [ip $i].instTerms.isInput 1] 0].net.name }
puts "WI START [o2_fmt [o2_m]] low [low] hold [get_property [report_timing -early -max_paths 1 -collection] slack]"
foreach f {w4_reg_2__6_ w6_reg_1__8_ w6_reg_1__6_ R_559 R_331 R_354 R_470 R_414 R_330 R_369 sR_r_reg_23__6_ sR_r_reg_23__7_ winbase_reg_23__6_ cuB_reg_23__4_ bs2_reg_23__11_ R_343 cS1L_reg_4_ G_BT_RS_2__q_a14_rs_q_reg f4_reg_2__1_ g_ML_4__r1_reg_12_ pd_reg_15_} {
  if {[catch { set n [dict get [mp $f] CK]; set d [wdrv $n]; set pn [innet $d]; set pd [wdrv $pn]
    puts "WI FLOP $f [dbGet [ip $f].cell.name] ck [format %.3f [get_property [get_pins $f/CK] arrival_max_rise]] D [o2_ep $f/D] Q [o2_fep $f] holdD [eh $f/D] leaf $d [dbGet [ip $d].cell.name] nsink [llength [dbGet [dbGet -p top.nets.name $n].instTerms]] parent $pd [dbGet [ip $pd].cell.name] npar [llength [dbGet [dbGet -p top.nets.name $pn].instTerms]]" } e]} { puts "WI FLOP $f ERR $e" } }
set ptr {}; foreach s [lsort $::dsr] { set d [wdrv [dbGet [lindex [dbGet -p [ip $s].instTerms.name $s/CLK] 0].net.name]]; puts "WI SRAM $s low [format %.4f [lowof $s]] rise [get_property [get_pins $s/CLK] arrival_max_rise] fall [get_property [get_pins $s/CLK] arrival_max_fall] slew [get_property [get_pins $s/CLK] slew_max_rise] leaf $d [dbGet [ip $d].cell.name]" }
proc wi {i ms {eps {}}} { set m0 [dbGet [ip $i].cell.name]; set st [dbGet [ip $i].pStatus]
  foreach m $ms { dbSet [ip $i].pStatus placed; setEcoMode -batchMode false -LEQCheck false -honorDontTouch false -honorFixedStatus false -refinePlace false -updateTiming true
    if {[catch {ecoChangeCell -inst $i -cell $m} e]} { puts "WI $i $m ERR $e"; setEcoMode -reset; continue }
    puts "WI $i $m0->[dbGet [ip $i].cell.name] free [o3_free $i [o3_box $i]] [o2_fmt [o2_m]] low [format %.4f [low]] hold [get_property [report_timing -early -max_paths 1 -collection] slack] | [lmap s $eps {expr {[string match G_* $s] ? "$s [format %.4f [lowof $s]]" : "$s [o2_ep $s]"}}]"
    ecoChangeCell -inst $i -cell $m0; setEcoMode -reset; flush stdout }
  dbSet [ip $i].pStatus $st }
wi CTS_ccl_a_inv_00013 {INVX8 INVX6 CLKINVX12} {G_PTR_0__u_ptr}
wi CTS_ccl_a_inv_00015 {INVX12 INVX8} {G_PTR_2__u_ptr}
wi CTS_ccl_a_inv_00016 {INVX12 INVX8} {G_PTR_3__u_ptr}
wi CTS_ccl_a_inv_00011 {INVX16 INVX12} {G_IMG_20__u_img G_IMG_21__u_img}
wi CTS_ccl_a_inv_00012 {INVX16 INVX12} {G_IMG_22__u_img G_IMG_23__u_img}
wi CTS_ccl_inv_00325 {CLKINVX16 CLKINVX8 CLKINVX20 INVX12} {G_PTR_0__u_ptr G_PTR_2__u_ptr}
wi CTS_ccl_inv_00326 {CLKINVX16 CLKINVX12} {G_PTR_3__u_ptr G_IMG_20__u_img G_IMG_22__u_img}
set w4 {w6_reg_1__8_/D w6_reg_1__6_/D}
wi CTS_cfo_inv_0_00531 {INVX20 CLKINVX16 CLKINVX20} $w4
wi CTS_cfo_inv_0_00532 {INVX12 INVX16 CLKINVX8 CLKINVX12} $w4
wi CTS_cfo_inv_0_00553 {INVX16 CLKINVX20} $w4
wi CTS_cfo_inv_0_00554 {INVX6 INVX4} $w4
set sr {winbase_reg_23__6_/D}
wi CTS_cfo_inv_0_00603 {INVX20 CLKINVX16 CLKINVX20} $sr
wi CTS_cfo_inv_0_00604 {INVX12 INVX16 CLKINVX12} $sr
puts "WI END [o2_fmt [o2_m]] low [low]"
exit 0
