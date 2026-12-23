# v7 APR: floorplan (32 x sram_1024x8_t13), power, place, CTS, route, post-route closure, sign-off export.
# env: P (simulation period, ns)  OPTC (CYCLE of the optimisation SDC, set by run_apr.sh to P+0.08)
#      UTIL (std util in the channels, from synthesised area) | ROWS "r0,r1" (rows per channel)   NCOL NROW PX YS CL CTU
#      PINCH (channel that gets the I/O pins, "all" = split)   MACMAP (file: inst col row)   PMD (max placement density)
#      FROM / STOP (fp power place cts ctsopt route post; FROM also repost (post-route loop again at P), icvfix (XY="x,y ..") or finish, all from DBS/pr)   CTSLT CTSTT CTSFO OUTINS EARLY DTGT DTIME DR2R DTBO STS R2OADJ R2OEFF POSTP LOOPS
# Guide numbers printed by "V7 G" are at the simulation period P without uncertainty (what the SDF simulation sees).
proc envd {n d} { expr {[info exists ::env($n)] && $::env($n) ne "" ? $::env($n) : $d} }
proc stage {n} { puts "V7 STAGE $n [clock format [clock seconds] -format %H:%M:%S]"; flush stdout }
proc stdA {} {set c [dbGet -e -p2 top.insts.cell.baseClass core]; set a 0.0; foreach x [dbGet $c.cell.size_x] y [dbGet $c.cell.size_y] {set a [expr {$a+$x*$y}]}; return $a}
proc rowA {} {set ra 0; foreach bx [dbGet top.fPlan.rows.box] {lassign $bx a b c d; set ra [expr {$ra+($c-$a)*($d-$b)}]}; return $ra}
proc sl {args} { set p [eval report_timing -max_paths 1 -collection $args]; expr {[sizeof_collection $p] ? [get_property $p slack] : 99.0} }
proc icgpins {} { get_pins -quiet -of [get_cells -quiet -hier -filter "ref_name=~TLATNCA*"] -filter "name==E" }
proc r2r {} { sl -late -from [all_registers] -to [all_registers] }
proc icge {} { set e [icgpins]; expr {[sizeof_collection $e] ? [sl -late -to $e] : 99.0} }
proc wns {} { expr {min([sl -late -to [all_registers]],[icge])} }
proc hwns {} { sl -early }
proc ndrc {} { verify_drc -limit 1000 -report out/rep_geom.rpt; set f [open out/rep_geom.rpt]; set g [read $f]; close $f
  return [expr {[regexp {Total Violations : (\d+)} $g -> n] ? $n : 0}] }
proc low {} { set mn 9.0; set op [lindex [get_property [get_clocks i_clk] period] 0]
  foreach i $::srams { set r [get_property [get_pins $i/CLK] arrival_max_rise]; set f [get_property [get_pins $i/CLK] arrival_max_fall]
    if {![string is double -strict $r] || ![string is double -strict $f]} continue
    set lo [expr {$::P/2.0 + $r - ($f - $op/2.0)}]; if {$lo < $mn} {set mn $lo} }
  return $mn }
proc tsum0 {tag} { # guide = slack at the optimisation SDC (period op, uncertainty 0.1) moved to period P, uncertainty 0
  set op [lindex [get_property [get_clocks i_clk] period] 0]; set u 0.0; if {[info exists ::unc]} {set u $::unc}
  set k [expr {$::P-$op+$u-$::padj}]; set ps [report_timing -collection -late -to [all_registers] -max_paths 5000 -max_slack [expr {-$k}]]
  set n 0; set tns 0.0; foreach_in_collection p $ps { incr n; set tns [expr {$tns+[get_property $p slack]+$k}] }
  set ::tfail $n; set ::ttns $tns; set lw [low]
  puts [format "V7 G %s P %.3f r2r %+.3f n %d tns %.1f in2r %+.3f icgE %+.3f sramin %+.3f tbout %+.3f hold %+.3f low %.3f std %.0f util %.3f" $tag $::P [expr {[r2r]+$k}] $n $tns \
    [expr {[sl -late -from [all_inputs] -to [all_registers]]+$k}] [expr {[icge]+$k}] [expr {[sl -late -to $::sin]+$k}] [expr {[sl -late -to [all_outputs]]+1.0-$::r2oadj+$k}] [hwns] $lw [stdA] [expr {[stdA]/[rowA]}]]; flush stdout
}
# the same failing-path count at other periods (ATP, before routing only: no crosstalk, so slack moves with the period)
# main 15:4x: letters m (one CEN / WEN flop per three image SRAMs) and p (pointer SRAM D pins through logic): worst setup and hold slack at those pins at every stage, moved to P, uncertainty 0. Before CTS the planned earlier clock (EARLY) is not in it
proc mpchk {tag} { set u 0.0; if {[info exists ::unc]} {set u $::unc}; set k [expr {$::P-[lindex [get_property [get_clocks i_clk] period] 0]+$u-$::padj}]; set o {}
  foreach {n g} {imgCEN IMG_*/CEN imgWEN IMG_*/WEN ptrD PTR_*/D* walCEN WAL_*/CEN walWEN WAL_*/WEN} { set ps [get_pins -quiet $g]; if {[sizeof_collection $ps] == 0} {lappend o "$n none"; continue}; set w 99; set h 99; set wp ""; set nb 0
    set s [sl -late -to $ps]; if {$s < 98} { set w [expr {$s+$k}]; set wp [get_object_name [get_property [report_timing -collection -late -max_paths 1 -to $ps] capturing_point]]; set nb [sizeof_collection [report_timing -collection -late -to $ps -max_paths 200 -max_slack [expr {-$k-0.0001}]]] }; set h [sl -early -to $ps]
    lappend o [format "%s %+.3f (%d of %d below 0, %s) hold %+.3f" $n $w $nb [sizeof_collection $ps] $wp $h] }
  puts "V7 MPCHK $tag [join $o { | }]"; flush stdout }
proc tsum {tag} { tsum0 $tag; if {[catch {mpchk $tag} e]} {puts "V7 MPCHK $tag failed: $e"} }
proc atper {tag} { set op [lindex [get_property [get_clocks i_clk] period] 0]
  foreach q [envd ATP {1.56 1.60}] { set k [expr {$q-$op+0.1-$::padj}]; set n 0; set tns 0.0; set w 99.0
    foreach_in_collection p [report_timing -collection -late -to [all_registers] -max_paths 5000 -max_slack [expr {-$k}]] { incr n; set x [expr {[get_property $p slack]+$k}]; set tns [expr {$tns+$x}]; if {$x < $w} {set w $x} }
    puts [format "V7 AT %s P %.2f n %d tns %.2f worst %s" $tag $q $n $tns [expr {$n ? [format %+.3f $w] : "clean"}]] }; flush stdout }
proc worst {f {n 300}} { report_timing -late -to [all_registers] -max_paths $n -nworst 1 -path_type full_clock > out/$f.rpt; set h [open out/$f.tsv w]
  foreach_in_collection p [report_timing -collection -late -to [all_registers] -max_paths 3000 -max_slack 0.0] { puts $h "[get_property $p slack]\t[get_object_name [get_property $p launching_point]]\t[get_object_name [get_property $p capturing_point]]" }; close $h }
proc cong {tag} {catch {earlyGlobalRoute}; set cg ""; catch {redirect cg {reportCongestion -overflow} -variable}; regexp {Overflow:[^\n]*} $cg cg; puts "V7 CONG $tag $cg"}
proc si_on {} { setDelayCalMode -SIAware true; setSIMode -setup_slack 3.0 -hold_slack 3.0
  if {![getDelayCalMode -SIAware -quiet]} {error "SI off"}; puts "V7 SI on setup [getSIMode -setup_slack -quiet] hold [getSIMode -hold_slack -quiet]" }
set r2oadj 0.0; set padj 0.0
proc groups {{on 1}} { set ::r2oadj [expr {$on ? [envd R2OADJ 1.0] : 0.0}]; # temporary priority groups; removed before anything is reported or saved for sign-off
  if {$on} { catch {group_path -name r2o -from [all_registers] -to [all_outputs]}; setPathGroupOptions r2o -effortLevel [envd R2OEFF high] -slackAdjustment [expr {[envd R2OADJ 1.0]+$::padj}]
    catch {group_path -name r2r -from [all_registers] -to [all_registers]}; setPathGroupOptions r2r -effortLevel high -slackAdjustment $::padj
    if {$::padj != 0} { catch {group_path -name in2r -from [all_inputs] -to [all_registers]}; setPathGroupOptions in2r -effortLevel low -slackAdjustment $::padj }
  } else { set ::padj 0.0; foreach g {r2o r2r in2r reg2reg} {catch {resetPathGroupOptions $g}; catch {reset_path_group -name $g}} } }
# crosstalk (timing windows) depends on the period: after routing, optimise at the real period P. The SDC keeps its 0.1 uncertainty; a temporary
# slack adjustment (removed before sign-off by groups 0) keeps the target at guide +0.02 as with OPTC = P+0.08.
proc real_period {} { if {![envd POSTP 1]} return
  set_interactive_constraint_modes [all_constraint_modes -active]
  create_clock [get_ports i_clk] -name i_clk -period $::P -waveform [list 0 [expr {$::P/2.0}]]; set_clock_uncertainty 0.1 [get_clocks i_clk]; set_propagated_clock [all_clocks]
  set_interactive_constraint_modes {}
  set ::padj 0.08; groups 1; puts "V7 REALP period [get_property [get_clocks i_clk] period] padj $::padj" }
# flops whose name matches a Tcl glob (character classes allowed: qr_reg_1[0-9]__*)
proc eflops {g} { set r {}; foreach_in_collection c [all_registers] { if {[get_property $c is_sequential] ne "true"} continue; set n [get_object_name $c]; if {[string match $g $n]} {lappend r $n} }; return $r }
# PRELATE=1: paths out of flops that get a later clock (EARLY with a negative value) are tightened by the same amount until the tree exists
proc lategroups {on} { if {![envd PRELATE 0]} return; set i 0
  foreach e [envd EARLY {}] { lassign [split $e :] g v; if {$v >= 0} continue; incr i; set n [eflops $g]; if {![llength $n]} {puts "V7 PRELATE $g no flops"; continue}
    if {$on} { group_path -name plate$i -from [get_cells $n] -to [all_registers]; setPathGroupOptions plate$i -effortLevel high -slackAdjustment $v; puts "V7 PRELATE $g $v on [llength $n] flops"
    } else { resetPathGroupOptions plate$i; reset_path_group -name plate$i } } }
# pre-CTS only: PREIN relaxes input paths (they gain about 0.8 ns once the tree exists), PREICG (negative) tightens clock-gate enables (gates sit higher in the tree)
proc pregroups {on} { set pi [envd PREIN 0]; set pg [envd PREICG 0]
  if {$on} {
    if {$pi != 0} { group_path -name pin2r -from [all_inputs] -to [all_registers]; setPathGroupOptions pin2r -effortLevel low -slackAdjustment $pi }
    if {$pg != 0} { group_path -name picg -from [all_registers] -to [icgpins]; setPathGroupOptions picg -effortLevel high -slackAdjustment $pg }
    if {$pi != 0 || $pg != 0} { puts "V7 PREGRP in2r $pi icg $pg pins [sizeof_collection [icgpins]]" }
  } else { foreach {g v} [list pin2r $pi picg $pg] { if {$v != 0} { resetPathGroupOptions $g; reset_path_group -name $g } } } }
# post-CTS optimisation only (v6 recipe): ICGW = weight of a clock-gate enable group, SQADJ = slack adjustment (negative = tighter) of the SRAM Q paths, weight 3
proc postgroups {on} { set iw [envd ICGW 0]; set sq [envd SQADJ 0]
  if {$on} {
    if {$sq != 0} { group_path -name sramq -from [get_cells $::srams] -to [all_registers]; setPathGroupOptions sramq -effortLevel high -weight 3 -slackAdjustment $sq }
    if {$iw != 0} { group_path -name icge -from [all_registers] -to [icgpins]; setPathGroupOptions icge -effortLevel high -weight $iw -slackAdjustment 0 }
    if {$iw != 0 || $sq != 0} { puts "V7 POSTGRP icg weight $iw sramq adj $sq" }
  } else { foreach {g v} [list icge $iw sramq $sq] { if {$v != 0} { resetPathGroupOptions $g; reset_path_group -name $g } } } }
# QCAP: load limit in pF on every SRAM Q net while optimising (main 12/23: CLK->Q <= P-0.010, 1.550 is reached at about 0.067 pF with clock slew .54 at the SRAMs); 0 = off. Taken off and checked in finish.tcl, never in the sign-off SDC
proc qcap {on} { set c [envd QCAP 0.055]; if {$c == 0} return; set q [get_pins -of_objects [get_cells $::srams] -filter "direction==out"]
  set_interactive_constraint_modes [all_constraint_modes -active]
  if {[catch { if {$on} {set_max_capacitance $c $q} else {reset_max_capacitance $q} } e]} {puts "V7 QCAP on=$on failed: $e"} else {puts "V7 QCAP on=$on $c pF, [sizeof_collection $q] pins"}
  set_interactive_constraint_modes {} }
# QWEIGHT: net weight of the SRAM Q nets for placement (6f106ae6, gu_t72c: 6); 0 = off
proc qweight {} { set w [envd QWEIGHT 6]; if {$w == 0} return; set n 0; set e ""; foreach s $::srams { foreach t [dbGet [dbGet -p top.insts.name $s].instTerms] { if {[dbGet $t.isOutput] && [dbGet $t.net] ne "0x0"} { if {![catch {specifyNetWeight [lindex [dbGet $t.net.name] 0] $w} e]} {incr n} } } }
  puts "V7 QWEIGHT $w on $n nets [expr {$n == 256 ? {} : $e}]"; flush stdout }
proc session {} { set ::P $::env(P); setMultiCpuUsage -localCpu [envd CPUS 8]; setAnalysisMode -analysisType onChipVariation -cppr both
  set ::unc 0.1
  set ::srams [dbGet [dbGet -p2 top.insts.cell.name sram_1024x8_t13].name]; set ::sin [get_pins -of_objects [get_cells $::srams] -filter "direction==in&&lib_pin_name!=CLK"]
  setOptMode -opt_enable_restructure false; setNanoRouteMode -routeAllowPinAsFeedthrough false; foreach c {TIEHI TIELO} {setDontUse $c true} }
proc restore {name} { restoreDesign DBS/$name.dat SCE; session }

# clock tree cells: every instance that drives a clock net. DUTYMODE: pair = one inverter pair per SRAM CLK pin inserted before CTS (TA #999236, #1000298), none = plain tree.
# No clock cell changes its master after CTS (cklock): dont_touch, useful skew off in post-CTS and post-route optimisation; ckcheck compares at the end.
proc ckall {} { set r {}; foreach n [dbGet -e -p top.nets.isClock 1] { foreach t [dbGet -e $n.instTerms] { if {[dbGet $t.isOutput]} { lappend r [dbGet $t.inst.name] } } }; return [lsort -unique $r] }
# post-route optimisation sizes clock cells and shrinks the SRAM low pulse (0.914 -> 0.865, host6 12/23). CKKEEP=1: clock cells from the port to the SRAM CLK pins get dont_touch before it.
proc ckpath {} { array set nn {}; foreach s $::srams { set pin [get_pins $s/CLK]
  for {set k 0} {$k < 60} {incr k} { set d [get_pins -quiet -of_objects [get_nets -of_objects $pin] -filter "direction==out"]; if {[sizeof_collection $d] != 1} break
    set c [get_cells -of_objects $d]; set n [get_object_name $c]; set nn($n) 1; set pin [get_pins -quiet -of_objects $c -filter "direction==in&&is_clock_pin==true"]
    if {[sizeof_collection $pin] != 1} { set pin [get_pins -quiet -of_objects $c -filter "direction==in"]; if {[string match V7_PAIR_* $n]} {set pin [get_pins $n/A]}; if {[sizeof_collection $pin] != 1} break } } }; return [array names nn] }
proc ckkeep {} { set ::ckn [ckpath]; foreach n $::ckn { dbSet [dbGet -p top.insts.name $n].dontTouch true }; set ::ckm [lmap n $::ckn {dbGet [dbGet -p top.insts.name $n].cell.name}]
  puts "V7 CKKEEP [llength $::ckn] clock cells to the SRAMs, dont_touch on [llength [lsearch -all -exact [lmap n $::ckn {dbGet [dbGet -p top.insts.name $n].dontTouch}] true]]" }
proc ckchanged {} { if {![info exists ::ckn]} return; set ch 0; foreach n $::ckn m $::ckm { set p [dbGet -e -p top.insts.name $n]; if {$p eq "" || [dbGet $p.cell.name] ne $m} {incr ch} }; puts "V7 CKKEEP changed $ch of [llength $::ckn]" }
# after CTS: write the clock cell list (out/ck_cts.txt, reference of the sign-off check) and fix the cells on the way to the SRAMs; CKLOCK=all fixes every clock cell and switches useful skew off
proc cklock {} { set ::ckl [ckall]; set f [open out/ck_cts.txt w]; foreach n $::ckl { puts $f "$n [dbGet [dbGet -p top.insts.name $n].cell.name]" }; close $f; puts "V7 CKLIST [llength $::ckl] clock cells -> out/ck_cts.txt"; ckfix }
proc ckfix {} { if {![envd CKKEEP 1]} return; if {[envd CKLOCK sram] eq "all"} { foreach n [ckall] { dbSet [dbGet -p top.insts.name $n].dontTouch true }; setOptMode -usefulSkew false; setOptMode -usefulSkewPostRoute false; puts "V7 CKLOCK all" } else ckkeep }
proc ckcheck {} { if {![file exists out/ck_cts.txt]} return; set f [open out/ck_cts.txt]; set L [split [string trim [read $f]] "\n"]; close $f; set c 0
  foreach l $L { lassign $l n m; set i [dbGet -e -p top.insts.name $n]; if {$i eq "" || [dbGet $i.cell.name] ne $m} {incr c; if {$c <= 10} {puts "V7 CKCHECK tool changed $n $m -> [expr {$i eq "" ? "gone" : [dbGet $i.cell.name]}]"}} }
  puts "V7 CKCHECK changed $c of [llength $L] added [expr {[llength [ckall]]-[llength $L]+$c}]" }
# DUTYMODE=pair: one pair of inverting cells in series before every SRAM CLK pin, inserted before CTS, fixed from then on. PAIR "first second"; a NOR2 gets both inputs on the inner net. Code of 6f106ae6.
proc pair_add {ca cb} { set rl {}; foreach r [dbGet top.fPlan.rows] { lappend rl [concat [lindex [dbGet $r.box] 0] [dbGet $r.orient]] }; set k 0
  # band rows are closed for the pairs when the flop fence is on: nearest normal row then
  if {[envd BAND 0] && [file exists bandflops.txt]} { source bandfence.tcl; set be [bandfence_edges]; set rl [lmap r $rl { set in 0; foreach q $be {if {[lindex $r 1] > [lindex $q 0]-0.1 && [lindex $r 3] < [lindex $q 1]+0.1} {set in 1}}; if {$in} continue; set r }] }
  foreach s $::srams { set ip [dbGet -p top.insts.name $s]; set t [dbGet -p2 $ip.instTerms.cellTerm.name CLK]; set n0 [dbGet $t.net.name]; lassign [lindex [dbGet $t.pt] 0] x y
    set a V7_PAIR_${k}_A; set b V7_PAIR_${k}_B; addNet V7_PAIR_${k}_n; addNet V7_PAIR_${k}_o; addInst -cell $ca -inst $a; addInst -cell $cb -inst $b
    detachTerm $s CLK; attachTerm $a A $n0; attachTerm $a Y V7_PAIR_${k}_n; attachTerm $b A V7_PAIR_${k}_n; attachTerm $b Y V7_PAIR_${k}_o; if {[string match NOR2* $cb]} {attachTerm $b B V7_PAIR_${k}_n}; attachTerm $s CLK V7_PAIR_${k}_o
    set best {}; foreach r $rl { lassign $r x0 y0 x1 y1 o; if {$x < $x0 || $x > $x1} continue; set d [expr {abs(($y0+$y1)/2.0-$y)}]; if {$best eq "" || $d < [lindex $best 0]} {set best [list $d $x0 $y0 $x1 $o]} }
    lassign $best d x0 y0 x1 o; set wa [dbGet [dbGet -p top.insts.name $a].cell.size_x]; set wb [dbGet [dbGet -p top.insts.name $b].cell.size_x]
    set xa [expr {$x0+round((min($x,$x1-$wa-$wb-1)-$x0)/0.46)*0.46}]; placeInstance $a $xa $y0 $o -placed; placeInstance $b [expr {$xa+$wa}] $y0 $o -placed; incr k }
  foreach n {VDD VSS} {globalNetConnect $n -type pgpin -pin $n -all}; refinePlace
  for {set i 0} {$i < $k} {incr i} { foreach e {A B} {dbSet [dbGet -p top.insts.name V7_PAIR_${i}_$e].dontTouch true}; foreach e {n o} {dbSet [dbGet -p top.nets.name V7_PAIR_${i}_$e].dontTouch true} }
  puts "V7 PAIR $k pairs $ca -> $cb inserted (addInst, attachTerm)"; pair_chk insert }
# every SRAM must still see: net -> A -> B -> its own CLK pin, one load each
proc pair_chk {tag} { set ok 0; set ty {}; set k 0
  foreach s $::srams { set a [dbGet -p top.insts.name V7_PAIR_${k}_A]; set b [dbGet -p top.insts.name V7_PAIR_${k}_B]; set no [dbGet [dbGet -p2 [dbGet -p top.insts.name $s].instTerms.cellTerm.name CLK].net]
    set nb [dbGet [dbGet -p2 $b.instTerms.cellTerm.name A].net]; if {[dbGet [dbGet -p2 $b.instTerms.cellTerm.name Y].net] eq $no && [dbGet [dbGet -p2 $a.instTerms.cellTerm.name Y].net] eq $nb && [llength [dbGet $no.instTerms]] == 2 && [llength [dbGet $nb.instTerms]] == 2+[string match NOR2* [dbGet $b.cell.name]]} {incr ok}
    lappend ty "[dbGet $a.cell.name]>[dbGet $b.cell.name]"; incr k }
  puts "V7 PAIRCHK $tag intact $ok of $k types [lsort -unique $ty]"; flush stdout }
proc lows {tag} { set op [lindex [get_property [get_clocks i_clk] period] 0]; report_timing -late -to $::sin -max_paths 1 -collection; set r {}; set tr {}; set sl {}
  foreach s $::srams { set c [get_pins $s/CLK]; set a [get_property $c arrival_max_rise]; lappend tr $a; lappend r [list $s [format %.3f [expr {$::P/2.0+$op/2.0+$a-[get_property $c arrival_max_fall]}]]]; lappend sl [get_property $c slew_max_rise] }
  set r [lsort -real -index 1 $r]; set v [lmap x $r {lindex $x 1}]
  puts [format "V7 LOWS %s P %.3f min %.3f mean %.4f max %.3f arrival %.3f..%.3f slew %s" $tag $::P [lindex $v 0] [expr ([join $v +])/[llength $v]] [lindex $v end] [lindex [lsort -real $tr] 0] [lindex [lsort -real $tr] end] [lindex [lsort -real $sl] end]]; puts "V7 LOWLIST $tag $r"; flush stdout }

set FROM [envd FROM fp]; set STOP [envd STOP {}]
file mkdir DBS out/timingReports
setMultiCpuUsage -localCpu [envd CPUS 8]

if {$FROM eq "fp"} {
set init_verilog $::env(NET)
set init_top_cell SCE
set init_lef_file [list library/lef/tsmc13fsg_8lm_cic.lef library/lef/antenna_8.lef sram_1024x8_t13_v3.vclef sram_1024x8_t13/sram_1024x8_t13_ant.lef]
set init_pwr_net VDD
set init_gnd_net VSS
set init_mmmc_file mmmc.view
init_design
foreach n {VDD VSS} {globalNetConnect $n -type pgpin -pin $n -all; globalNetConnect $n -type net -net $n -all}
setDesignMode -process 130
session
foreach c [dbGet -e [dbGet -p head.libCells.name RF*].name] {setDontUse $c true}
set A0 [stdA]; puts "V7 STDAREA synthesized $A0"
# ---- floorplan ------------------------------------------------------------------
# NROW macro rows in NROW/2 mirrored pairs; each pair faces one std-cell channel (SRAM pins are on the bottom edge: R0 pins down, MX pins up).
set MW 287.51; set MH 241.93; set PX [envd PX 288.11]; set YS [envd YS -0.6]
set NCOL [envd NCOL 8]; set NROW [envd NROW 4]; set NCH [expr {$NROW/2}]
set RH 3.69; set CL [envd CL 0.6]; set CTU [envd CTU 0.6]
# BAND=n (0, 2 or 4): n more rows at every channel edge, under the SRAM's own METAL3 ring: inside its LEF SIZE, outside its OVERLAP box (TA A151 #999707, A98 #997118). ROWS stays the number of rows between the macros
# needs CL=CTU=0, FLIP1ST=1 and even ROWS: rails VDD 0, VSS 3.69, VDD 7.38, VSS 11.07, VDD 14.76 um deep. Power in band_pg.tcl
set BAND [envd BAND 0]; if {$BAND ni {0 2 4}} {error "BAND must be 0, 2 or 4"}; if {$BAND && ($CL != 0 || $CTU != 0 || ![envd FLIP1ST 0])} {error "BAND needs CL=0 CTU=0 FLIP1ST=1"}; set BD [expr {$BAND*$RH}]
set W [expr {ceil(((($NCOL-1)*$PX)+$MW)/0.46-1e-6)*0.46}]
if {[info exists ::env(ROWS)]} { set rl [split $::env(ROWS) ,] } else {
  set tot [expr {int(ceil($A0/[envd UTIL 0.78]/($W*$RH)))}]; set rl {}
  for {set i 0} {$i < $NCH} {incr i} { lappend rl [expr {int(ceil(double($tot)/$NCH))}] } }
while {[llength $rl] < $NCH} { lappend rl [lindex $rl end] }
# y of each macro row / channel start
set ys {}; set chy {}; set y 0.0
for {set c 0} {$c < $NCH} {incr c} {
  set nr [lindex $rl $c]; set chh [expr {$nr*$RH + 2*$CL}]
  if {$c == $NCH-1} {set chh [expr {$nr*$RH + $CL + $CTU}]}
  lappend ys $y; lappend chy [expr {$y+$MH+$CL}]
  set y1 [expr {$y+$MH+$chh}]; lappend ys $y1
  set y [expr {$y1+$MH-$YS}]
}
set H0 [expr {[lindex $ys end]+$MH}]; set H [expr {ceil($H0/0.41-1e-6)*0.41}]
floorPlan -b 0 0 $W $H 0 0 $W $H 0 0 $W $H
puts "V7 DIE $W x $H area [expr {$W*$H}] rows $rl NCOL $NCOL NROW $NROW PX $PX YS $YS"
# slots: image lanes -> channel c gets lanes [c*L/NCH ..], 2 macro rows x image columns; ptr/wall -> centre columns
set ncc [expr {int(ceil(8.0/$NROW))}]; set cc {}; for {set c 0} {$c < $ncc} {incr c} {lappend cc [expr {$NCOL/2-$ncc/2+$c}]}; set icols {}
for {set c 0} {$c < $NCOL} {incr c} { if {[lsearch $cc $c] < 0} {lappend icols $c} }
set ors {}; for {set r 0} {$r < $NROW} {incr r} { lappend ors [expr {$r%2 ? "R0" : "MX"}] }
set mac [lsort -dictionary [dbGet -p2 top.insts.cell.name sram_1024x8_t13]]
set img {}; set oth {}
foreach m $mac { if {[regexp -nocase {IMG} [dbGet $m.name]] } {lappend img $m} else {lappend oth $m} }
set per [expr {([llength $img]+$NCH-1)/$NCH}]; array set slot {}
set k 0
foreach m $img { set c [expr {$k/$per}]; set j [expr {$k%$per}]; set col [lindex $icols [expr {$j/2}]]; set row [expr {2*$c + $j%2}]; set slot([dbGet $m.name]) [list $col $row]; incr k }
set os {}; for {set r 0} {$r < $NROW} {incr r} { foreach c $cc {lappend os [list $c $r]} }
set k 0; foreach m [lsort -dictionary -command {apply {{a b} {string compare [dbGet $a.name] [dbGet $b.name]}}} $oth] { set slot([dbGet $m.name]) [lindex $os $k]; incr k }
if {[info exists ::env(MACMAP)] && $::env(MACMAP) ne ""} { set f [open $::env(MACMAP)]; foreach l [split [read $f] "\n"] { if {[llength $l] == 3} { set slot([lindex $l 0]) [lrange $l 1 2] } }; close $f }
set seen {}
foreach m $mac {
  set nm [dbGet $m.name]; lassign $slot($nm) col row
  if {[lsearch $seen "$col,$row"] >= 0} { error "slot $col,$row used twice ($nm)" }; lappend seen "$col,$row"
  placeInstance $nm [expr {$col*$PX}] [lindex $ys $row] [lindex $ors $row]
  dbSet $m.pStatus fixed
}
puts "V7 MACMAP [envd MACMAP none]: [lmap m $mac {set nm [lindex [dbGet $m.name] 0]; format "%s=%s" $nm [join $slot($nm) ,]}]"
puts "V7 MACROS [llength $mac] placed ([llength $img] image, [llength $oth] other)"
deleteRow -all
set k 0; foreach yl $chy { set nr [expr {[lindex $rl $k]+2*$BAND}]; set yl [expr {$yl-$BD}]; set cmd [list createRow -noCheck -site TSM13SITE -area [list 0 $yl $W [expr {$yl+$nr*$RH}]]]
  # FLIP1ST=1: first row of each channel upside down, so the rail next to the macros is VDD (the SRAM's outer ring is VDD); needs an even row count (cd5850dd, gapi12_7272)
  if {[envd FLIP1ST 0]} { if {$nr%2} {error "FLIP1ST needs an even row count"}; lappend cmd -flip1st }; eval $cmd; incr k }
# macro slots without a macro (31-SRAM version) get std-cell rows that continue the grid of their channel; no effect when every slot is used
set SX [envd SLOTX 1.2]
for {set r 0} {$r < $NROW} {incr r} { for {set c 0} {$c < $NCOL} {incr c} { if {[lsearch $seen "$c,$r"] >= 0 || ![envd SLOTROWS 1]} continue
  set ch [expr {$r/2}]; set y0 [lindex $chy $ch]; set nr [lindex $rl $ch]; set yr [lindex $ys $r]
  if {$r%2} { set yb [expr {$y0+$nr*$RH}]; set n [expr {int(floor(($yr+$MH-$yb)/$RH+1e-6))}]; set odd [expr {$nr%2}]
  } else { set n [expr {int(floor(($y0-$yr)/$RH+1e-6))}]; set yb [expr {$y0-$n*$RH}]; set odd [expr {$n%2}] }
  set xa [expr {ceil(($c*$PX+$SX)/0.46-1e-6)*0.46}]; set xb [expr {floor(($c*$PX+$MW-$SX)/0.46+1e-6)*0.46}]
  set cmd [list createRow -noCheck -site TSM13SITE -area [list $xa $yb $xb [expr {$yb+$n*$RH}]]]; if {$odd} {lappend cmd -flip1st}
  eval $cmd; puts "V7 SLOTROWS col $c row $r: $n rows x $xa..$xb y $yb..[expr {$yb+$n*$RH}] flip1st $odd" } }
array unset rory; foreach r [dbGet top.fPlan.rows] { set yy [format %.2f [lindex [lindex [dbGet $r.box] 0] 1]]; set o [dbGet $r.orient]
  if {[info exists rory($yy)] && $rory($yy) ne $o} {error "row flip mismatch at y $yy"}; set rory($yy) $o }
set pv {}; foreach yy [lsort -real [array names rory]] { if {$pv ne "" && abs($yy-$pv-$RH) < 0.02 && $rory($yy) eq $rory([format %.2f $pv])} {error "rows at $pv and $yy have the same orientation"}; set pv $yy }
foreach m $mac {lassign [lindex [dbGet $m.box] 0] a b c d; if {$d > $H + 1e-6 || $c > $W + 1e-6} {error "macro $m outside die"}}
puts "V7 ROWS [llength [dbGet top.fPlan.rows]] area [rowA] -> synthesized util [format %.3f [expr {$A0/[rowA]}]]"
# I/O pins on the left edge
set ios [dbGet top.terms.name]; set n [llength $ios]; set pc [envd PINCH all]; set k 0
set chs {}; for {set c 0} {$c < $NCH} {incr c} { if {$pc eq "all" || $pc == $c} {lappend chs $c} }
foreach c $chs {
  set m [llength $chs]; set sub [lrange $ios [expr {$k*$n/$m}] [expr {($k+1)*$n/$m-1}]]; incr k
  set ya [expr {[lindex $chy $c]+10}]; set yb [expr {[lindex $chy $c]+[lindex $rl $c]*$RH-10}]
  editPin -pin $sub -side Left -layer M3 -spreadType range -start [list 0 $ya] -end [list 0 $yb] -fixedPin 1
}
stage power
set D 7.0
addRing -nets {VDD VSS} -type block_rings -around user_defined -user_defined_region [list $D $D $D [expr {$H-$D}] [expr {$W-$D}] [expr {$H-$D}] [expr {$W-$D}] $D] -layer {top M7 bottom M7 left M8 right M8} -width 2 -spacing 1.0 -offset 1.0
sroute -connect {corePin blockPin} -nets {VDD VSS} -layerChangeRange {M1 M8} -blockPinTarget {nearestTarget} -allowJogging 0 -allowLayerChange 1 -blockPin useLef -corePinTarget {ring} -crossoverViaLayerRange {M1 M8}
# M6W=3: wider METAL6 stripes; the first VDD/VSS set stays exactly 2 um (p.28, #1000978, main 15:2x)
if {[envd M6W 2] == 2 && [envd M6D 120] == 120} {
addStripe -nets {VDD VSS} -layer M6 -direction vertical -width 2 -spacing 2 -set_to_set_distance 120 -start_from left -start_offset 52.54 -block_ring_top_layer_limit M6 -block_ring_bottom_layer_limit M4 -padcore_ring_top_layer_limit M8 -padcore_ring_bottom_layer_limit M7
} else {
addStripe -nets {VDD VSS} -layer M6 -direction vertical -width 2 -spacing 2 -start_from left -start_offset 52.54 -number_of_sets 1 -block_ring_top_layer_limit M6 -block_ring_bottom_layer_limit M4 -padcore_ring_top_layer_limit M8 -padcore_ring_bottom_layer_limit M7
addStripe -nets {VDD VSS} -layer M6 -direction vertical -width [envd M6W 2] -spacing 2 -set_to_set_distance [envd M6D 120] -start_from left -start_offset [expr {52.54+[envd M6D 120]}] -block_ring_top_layer_limit M6 -block_ring_bottom_layer_limit M4 -padcore_ring_top_layer_limit M8 -padcore_ring_bottom_layer_limit M7
}
# TA v3 SRAM LEF: VSS ring reachable on M4 only at the macro sides -> one M6 VSS stripe per macro column (v6 recipe)
addStripe -nets {VSS} -layer M6 -direction vertical -width [envd M6W 2] -set_to_set_distance $PX -start_from left -start_offset 11.6 -number_of_sets $NCOL -block_ring_top_layer_limit M6 -block_ring_bottom_layer_limit M4 -padcore_ring_top_layer_limit M8 -padcore_ring_bottom_layer_limit M7
if {$BAND} {source band_pg.tcl} else {source edgepile.tcl}
flush stdout; if {![catch {exec grep -c "BAND WARN no free place" apr.out} e]} {puts "V7 STOP power: $e band straps without a free place = supply short (13fc90c6 15:33)"; exit}
saveDesign DBS/power
verify_drc -limit 200 -report out/fp_geom.rpt
verifyConnectivity -type special -noAntenna -report out/fp_conn.rpt
if {$STOP eq "power"} { puts "V7 STOP power"; exit }
if {$STOP eq "fp"} { puts "V7 STOP fp"; exit }
}
if {$FROM eq "place"} { restore power }
if {$FROM in {fp place}} {
stage place; qcap 1; qweight
if {[envd PINROOM 0] > 0} {source pinroom.tcl; pinroom_on} else {puts "V7 PINROOM none"}
if {$BAND && [file exists bandflops.txt]} {source bandfence.tcl; bandfence_on}
setPlaceMode -place_global_place_io_pins false
if {[envd PMD ""] ne ""} {setPlaceMode -place_global_max_density $::env(PMD)}
setOptMode -fixFanoutLoad true
groups 1; pregroups 1; lategroups 1; setOptMode -setupTargetSlack [envd PRESTS 0.0]
place_design
cong place
optDesign -preCTS
pregroups 0; lategroups 0; setOptMode -setupTargetSlack 0.0
cong opt; tsum preopt; worst preopt
setTieHiLoMode -cell {TIEHI TIELO} -maxFanout 1 -honorDontUse false
addTieHiLo -prefix V7_TIE_
refinePlace
checkPlace out/checkplace_pre.rpt
saveDesign DBS/place
if {[envd BAND 0] && [file exists bandflops.txt]} {source bandfence.tcl; bandfence_count place}
saveNetlist out/st_place.v -excludeLeafCell
source omchk.tcl
if {$STOP eq "place"} { puts "V7 STOP place"; exit }
}
if {$FROM eq "cts"} { restore place; if {abs([lindex [get_property [get_clocks i_clk] period] 0]-$::P-0.08) > 0.001} { update_constraint_mode -name func_mode -sdc_files [list [file normalize SCE_apr.sdc]] }
  puts "V7 OPTCLK [lindex [get_property [get_clocks i_clk] period] 0]" }
if {$FROM in {fp place cts}} {
stage cts; qcap 1; if {[envd BAND 0] && [file exists bandflops.txt]} {source bandfence.tcl; source bandhold.tcl; bandhold_on}
set_ccopt_property buffer_cells {CLKBUFX2 CLKBUFX3 CLKBUFX4 CLKBUFX6 CLKBUFX8 CLKBUFX12 CLKBUFX16 CLKBUFX20}
set_ccopt_property inverter_cells {CLKINVX4 CLKINVX6 CLKINVX8 CLKINVX12 CLKINVX16 CLKINVX20}
set_ccopt_property use_inverters true
set_ccopt_property clock_gating_cells {TLATNCAX2 TLATNCAX3 TLATNCAX4 TLATNCAX6 TLATNCAX8}
set_ccopt_property leaf_inverter_cells {INVX8 INVX12 INVX16 INVX20}
set_ccopt_property -net_type leaf target_max_trans [envd CTSLT 0.15]
foreach nt {trunk top} { set_ccopt_property -net_type $nt target_max_trans [envd CTSTT 0.15] }
set_ccopt_property max_fanout [envd CTSFO 40]
set_ccopt_property update_io_latency false
catch {set_ccopt_property cts_merge_clock_gates true}; catch {set_ccopt_property cts_merge_clock_logic true}
# output flops are clocked earlier: the testbench samples o_* one period after the clock at the port
set oi [envd OUTINS 0.50]; set ok 0
if {$oi > 0} { foreach_in_collection c [all_fanin -to [all_outputs] -startpoints_only -only_cells] {
  set ck [get_pins -quiet [get_object_name $c]/CK]; if {[sizeof_collection $ck] == 0} continue
  set_ccopt_property -pin [get_object_name $ck] insertion_delay $oi; incr ok }
  puts "V7 OUTINS $oi on $ok flops" }
# earlier clock for chosen launch flops: EARLY "glob:ns ..." (e.g. icen_reg*:0.12 for the flops that drive the SRAM CEN pins)
foreach e [envd EARLY {}] { lassign [split $e :] g v; set ok 0
  foreach n [eflops $g] { set_ccopt_property -pin $n/CK insertion_delay $v; incr ok }
  puts "V7 EARLY $g $v on $ok flops" }
# SRAMs clocked earlier: SRAMEARLY "glob:ns ..." on the CLK pins
foreach e [envd SRAMEARLY {}] { lassign [split $e :] g v; set ok 0
  foreach m $::srams { if {[string match $g $m]} { set_ccopt_property -pin $m/CLK insertion_delay $v; incr ok } }; puts "V7 SRAMEARLY $g $v on $ok" }
# ICGLOW=1: do not merge clock gates, clone them so that they sit close to their flops
if {[envd ICGLOW 0]} { set_ccopt_property cts_merge_clock_gates false; set_ccopt_property clone_clock_gates true
  puts "V7 ICGLOW merge [get_ccopt_property cts_merge_clock_gates] clone [get_ccopt_property clone_clock_gates]" }
# CTSSKEW: absolute skew target (v6: 0.06)
if {[envd CTSSKEW 0] > 0} { set_ccopt_property target_skew $::env(CTSSKEW); set_ccopt_property override_minimum_skew_target true; puts "V7 CTSSKEW [get_ccopt_property target_skew] override [get_ccopt_property override_minimum_skew_target]" }
if {[envd DUTYMODE pair] eq "pair"} { lassign [envd PAIR {CLKINVX4 NOR2X6}] pa pb; pair_add $pa $pb; set f [open out/pair.txt w]; puts $f "$pa $pb"; close $f
  # PAIRLEAF=<ns>: CTS treats the pair input as a leaf and allows for the pair's delay (4d44f7ae); timing sees the real pair
  if {[envd PAIRLEAF 0] > 0} { for {set i 0} {$i < [llength $::srams]} {incr i} { set_ccopt_property -pin V7_PAIR_${i}_A/A sink_type stop; set_ccopt_property -pin V7_PAIR_${i}_A/A insertion_delay $::env(PAIRLEAF) }; puts "V7 PAIRLEAF $::env(PAIRLEAF)" } }
# CCFULL=1: tree with useful skew and datapath optimisation (-cts switches both off)
if {[envd CCFULL 0]} { if {[envd CCSKEW ""] ne ""} {setOptMode -usefulSkewCCOpt $::env(CCSKEW)}
  puts "V7 CCFULL usefulSkew [getOptMode -usefulSkew -quiet] ccopt [getOptMode -usefulSkewCCOpt -quiet]"
  setOptMode -setupTargetSlack [envd STS 0.02]; clock_opt_design } else { clock_opt_design -cts }
# propagated clock from the port; a source latency, if the tool ever sets one, stays (TA #997106)
set_interactive_constraint_modes [all_constraint_modes -active]
set_propagated_clock [all_clocks]
set_interactive_constraint_modes {}
groups 1
report_ccopt_clock_trees -file out/cts_trees.rpt
report_ccopt_skew_groups -file out/cts_skew.rpt
saveDesign DBS/cts
if {[envd BAND 0] && [file exists bandflops.txt]} {source bandfence.tcl; bandfence_count cts}
saveNetlist out/st_cts.v -excludeLeafCell
tsum cts
}
if {$FROM eq "ctsopt"} { restore cts
  set_interactive_constraint_modes [all_constraint_modes -active]; set oc [envd OPTC [expr {$::P+0.08}]]
  create_clock [get_ports i_clk] -name i_clk -period $oc -waveform [list 0 [expr {$oc/2.0}]]; set_clock_uncertainty 0.1 [get_clocks i_clk]; set_propagated_clock [all_clocks]; set_interactive_constraint_modes {}
  puts "V7 CTSOPT clock [get_property [get_clocks i_clk] period]"; groups 1; tsum cts }
if {$FROM in {fp place cts ctsopt}} {
cklock; lows tree; if {[file exists out/pair.txt]} {pair_chk tree}
stage ctsopt; if {[envd BAND 0] && [file exists BANDREL.on]} {source bandfence.tcl; source bandhold.tcl; bandhold_off; puts "V7 BANDREL flops free after CTS, fence only"}; qcap 1; setOptMode -setupTargetSlack [envd STS 0.02] -holdTargetSlack 0.01
postgroups 1; optDesign -postCTS; saveNetlist out/st_ctsopt_s.v -excludeLeafCell; optDesign -postCTS -hold; postgroups 0; tsum ctsopt; atper ctsopt; lows ctsopt; worst ctsopt
saveDesign DBS/ctsopt
if {[envd BAND 0] && [file exists bandflops.txt]} {source bandfence.tcl; bandfence_count ctsopt}
saveNetlist out/st_ctsopt.v -excludeLeafCell
if {$STOP eq "cts"} { puts "V7 STOP cts"; exit }
# FAILSTOP=n: more failing paths than this at P after ctsopt = not worth the post-route time (gu_i74L 32, v71i_70 190); DBS/ctsopt is saved, FROM=route continues
if {[envd FAILSTOP 0] > 0 && $::tfail > [envd FAILSTOP 0]} { puts "V7 STOP ctsopt $::tfail failing, limit [envd FAILSTOP 0]"; exit }
if {[envd FAILTNS 0] < 0 && $::ttns < [envd FAILTNS 0]} { puts "V7 STOP ctsopt TNS $::ttns, limit [envd FAILTNS 0]"; exit }
}
if {$FROM eq "route"} { restore ctsopt }
if {$FROM in {fp place cts ctsopt route}} {
# slew limit on long signal nets before routing (4d44f7ae); only when the file LONGSLEW.on exists in the run directory
if {[file exists LONGSLEW.on]} { set ::env(LONGSLEW) 0.35; set ::env(LONGLEN) 300; source longslew.tcl }
# flop types whose QN (or Q) no instance uses fail LVS: repaired before routing (v10: one EDFFTRXL; v74_A: DFFTRX1 tmg_reg_1_), again after the post-route passes, checked before the finish step
set ::env(PREROUTE) 1; source qnfix.tcl; unset ::env(PREROUTE); puts "V7 QN unused before routing: [qnunused]"
if {[envd LONGNET 0]} { source longnet.tcl }
if {[envd BAND 0] && [file exists bandsize.tcl]} {source bandfence.tcl; source bandsize.tcl; bandsize preroute; tsum bandsize}
stage route
setNanoRouteMode -routeWithTimingDriven false -routeWithSiDriven true -routeInsertAntennaDiode true -routeAntennaCellName ANTENNA -drouteFixAntenna true -drouteEndIteration 40
routeDesign
setExtractRCMode -engine postRoute -coupled true; si_on; extractRC; tsum route; puts "V7 DRC route [ndrc]"
saveDesign DBS/route
if {[envd BAND 0] && [file exists bandflops.txt]} {source bandfence.tcl; bandfence_count route}
saveNetlist out/st_route.v -excludeLeafCell
if {$STOP eq "route"} { puts "V7 STOP route"; exit }
}
# repair on the routed layout when the pulse is short at P: duty step, reroute, then setup / hold recovery with those cells fixed and without post-route useful skew (worked on gu_i74L)
proc lowfix {} { if {[low] < 0.897} {puts "V7 LOW [low] short at $::P: close at a longer period, no clock cell is swapped"}; if {![envd POSTDUTY 0] || [low] >= 0.897} return; stage lowfix; puts "V7 LOWFIX before low [low] setup [wns] hold [hwns]"
  foreach {k v} {DTGT 0.900 DR2R 0.004 DTBO 0.05 DTIME 600} {set ::env($k) [envd PD_$k $v]}; uplevel #0 {source duty.tcl}
  setNanoRouteMode -routeWithTimingDriven false -routeWithSiDriven true -routeInsertAntennaDiode true -routeAntennaCellName ANTENNA -drouteFixAntenna true -drouteEndIteration 40
  ecoRoute; extractRC; if {[ndrc] > 0} {ecoRoute -fix_drc; extractRC}; tsum lowduty; ckkeep; setOptMode -usefulSkewPostRoute false; groups 1; setOptMode -setupTargetSlack [envd STS 0.02] -holdTargetSlack 0.01
  set g [expr {$::P-[lindex [get_property [get_clocks i_clk] period] 0]+0.1-$::padj}]
  for {set k 0} {$k < 2} {incr k} { if {[wns]+$g >= 0.004 && [hwns] >= 0} break; optDesign -postRoute -setup -hold; if {[ndrc] > 0} {ecoRoute -fix_drc; extractRC}; tsum lowopt$k }
  ckchanged; puts "V7 LOWFIX after low [low] guide [expr {[wns]+$g}] hold [hwns] drc [ndrc]" }
if {$FROM in {icvfix spot lowfix antfix finish}} { restore pr; setExtractRCMode -engine postRoute -coupled true; si_on; set_analysis_view -setup {av_max} -hold {av_min av_max}; set ::padj [expr {[envd POSTP 1] ? 0.08 : 0.0}]
  source qnfix.tcl; source antfix.tcl; if {$FROM eq "icvfix"} { stage icvfix; source icvfix.tcl }; if {$FROM eq "spot"} { stage spot; source spot.tcl }; if {$FROM eq "lowfix"} { lowfix; saveDesign DBS/pr; saveNetlist out/st_pr.v -excludeLeafCell }
  if {$FROM ne "finish"} { antfix; saveDesign DBS/pr; saveNetlist out/st_pr.v -excludeLeafCell } }
if {$FROM ni {icvfix spot lowfix antfix finish}} {
if {$FROM eq "post"} { restore route }
if {$FROM eq "repost"} { restore pr }  ; # finished layout, optimised again at another P (crosstalk depends on the period)
# POKEEP "glob ...": cells that post-route repair must not delete or resize (6f106ae6, gu_s74c: buffer behind drl5 deleted, klq flops shrunk). Set again before every pass, so buffers made by the pass before are found too; taken off before the flop fix and before the finish step.
proc pokeep {w} { if {[envd POKEEP {}] eq ""} return; if {![info exists ::pok]} {set ::pok {}}; set all [dbGet top.insts.name]; set r ""; set new 0
  foreach g $::env(POKEEP) { set n [lsearch -all -inline -glob $all $g]; append r " $g [llength $n]"; if {![llength $n]} {append r " (NONE FOUND)"}
    foreach i $n { set x [dbGet -p top.insts.name $i]; set o [dbGet $x.dontTouch]; if {$o ne "true"} { dbSet $x.dontTouch true; if {![dict exists $::pok $i]} {dict set ::pok $i $o}; incr new } } }
  puts "V7 POKEEP $w on, cells found:$r; newly fixed $new" }
proc pokeep_off {w} { if {![info exists ::pok]} return; set k 0; set gone 0; dict for {i o} $::pok { set x [dbGet -e -p top.insts.name $i]; if {$x eq ""} {incr gone; continue}; dbSet $x.dontTouch $o; incr k }; set ::pok {}; puts "V7 POKEEP $w off on $k cells, $gone no longer there" }
if {[llength [dbGet -e top.fPlan.pBlkgs.name PINROOM_*]]} {source pinroom.tcl; pinroom_off}
# limits after pass 1 from the file STOP1 ("ends tns worst"); DBS/pro0 is saved before
proc stop1 {} { if {![file exists STOP1]} return; set f [open STOP1]; lassign [read $f] e t w; close $f; set k [expr {$::P-[lindex [get_property [get_clocks i_clk] period] 0]+0.1-$::padj}]; set n 0; set a 0.0; set m 9.0
  foreach_in_collection p [report_timing -collection -late -to [all_registers] -max_paths 5000 -max_slack [expr {-$k}]] { set x [expr {[get_property $p slack]+$k}]; incr n; set a [expr {$a+$x}]; if {$x < $m} {set m $x} }
  set ok [expr {$n <= $e && $a >= $t-0.0005 && $m >= $w-0.0005}]; puts [format "V7 STOP1 ends %d tns %.3f worst %+.4f limits %s %s %s: %s" $n $a $m $e $t $w [expr {$ok ? "goes on" : "STOP"}]]; flush stdout; if {!$ok} {puts "V7 STOP pass1"; exit} }
stage postroute_opt; qcap 1
setExtractRCMode -engine postRoute -coupled true; si_on; groups 1; real_period; tsum post0
set_analysis_view -setup {av_max} -hold {av_min av_max}
setOptMode -setupTargetSlack [envd STS 0.02] -holdTargetSlack 0.01
ckfix
for {set i 0} {$i < 2} {incr i} { pokeep pro$i; optDesign -postRoute -setup -hold; saveNetlist out/st_pro$i.v -excludeLeafCell; tsum pro$i; if {$i == 0} {saveDesign DBS/pro0; worst pro0 300; stop1} else {saveDesign DBS/pro$i} }
pokeep_off qnfix
source qnfix.tcl
catch {editTrim -nets {VDD VSS}}
proc better {d w h bd bw bh} { set c [expr {$d==0 && $w>=0 && $h>=0}]; set b [expr {$bd==0 && $bw>=0 && $bh>=0}]; if {$c != $b} {return $c}
  if {($h>=0) != ($bh>=0)} {return [expr {$h>=0}]}; expr {$w-0.005*$d > $bw-0.005*$bd+0.0005} }
set gk [expr {$::P-[lindex [get_property [get_clocks i_clk] period] 0]+0.1-$::padj}]
set bd 99999; set bw -99.0; set bh -99.0; set bk -1; set stall 0
for {set k 0} {$k < [envd LOOPS 5]} {incr k} {
  set d [ndrc]; set w [expr {[wns]+$gk}]; set h [hwns]; puts "V7 LOOP $k drc $d guide $w hold $h"
  if {[better $d $w $h $bd $bw $bh]} { set bd $d; set bw $w; set bh $h; set bk $k; set stall 0; saveDesign DBS/pr_best } else { incr stall }
  if {($d == 0 && $w >= 0 && $h >= 0) || $stall >= 2} break
  if {$d > 0} { ecoRoute -fix_drc }
  if {[wns]+$gk < 0 || [hwns] < 0} { pokeep loop$k; optDesign -postRoute -setup -hold; saveNetlist out/st_loop$k.v -excludeLeafCell }
}
if {$bk >= 0 && $bk < $k} { set d [ndrc]; set w [expr {[wns]+$gk}]; set h [hwns]
  if {[better $bd $bw $bh $d $w $h]} { puts "V7 LOOPBEST restore loop $bk"; freeDesign; restore pr_best; setExtractRCMode -engine postRoute -coupled true; si_on; set_analysis_view -setup {av_max} -hold {av_min av_max} } }
ckchanged; ckcheck; if {[file exists out/pair.txt]} {pair_chk final}; lows final; lowfix
pokeep_off final
source antfix.tcl; antfix
puts "V7 QN unused after opt: [qnunused]"
tsum loopend; worst loopend 100
saveDesign DBS/pr
saveNetlist out/st_pr.v -excludeLeafCell
if {$STOP eq "post"} { puts "V7 STOP post"; exit }
}
ckcheck
stage finish
source finish.tcl
