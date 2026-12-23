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
proc tsum {tag} { # guide = slack at the optimisation SDC (period op, uncertainty 0.1) moved to period P, uncertainty 0
  set op [lindex [get_property [get_clocks i_clk] period] 0]; set u 0.0; if {[info exists ::unc]} {set u $::unc}
  set k [expr {$::P-$op+$u-$::padj}]; set ps [report_timing -collection -late -to [all_registers] -max_paths 5000 -max_slack [expr {-$k}]]
  set n 0; set tns 0.0; foreach_in_collection p $ps { incr n; set tns [expr {$tns+[get_property $p slack]+$k}] }
  set lw [low]
  puts [format "V7 G %s P %.3f r2r %+.3f n %d tns %.1f in2r %+.3f icgE %+.3f sramin %+.3f tbout %+.3f hold %+.3f low %.3f std %.0f util %.3f" $tag $::P [expr {[r2r]+$k}] $n $tns \
    [expr {[sl -late -from [all_inputs] -to [all_registers]]+$k}] [expr {[icge]+$k}] [expr {[sl -late -to $::sin]+$k}] [expr {[sl -late -to [all_outputs]]+1.0-$::r2oadj+$k}] [hwns] $lw [stdA] [expr {[stdA]/[rowA]}]]; flush stdout
}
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
proc session {} { set ::P $::env(P); setMultiCpuUsage -localCpu [envd CPUS 8]; setAnalysisMode -analysisType onChipVariation -cppr both
  set ::unc 0.1
  set ::srams [dbGet [dbGet -p2 top.insts.cell.name sram_1024x8_t13].name]; set ::sin [get_pins -of_objects [get_cells $::srams] -filter "direction==in&&lib_pin_name!=CLK"]
  setOptMode -opt_enable_restructure false; setNanoRouteMode -routeAllowPinAsFeedthrough false; foreach c {TIEHI TIELO} {setDontUse $c true} }
proc restore {name} { restoreDesign DBS/$name.dat SCE; session }

# one pair of inverters in front of every SRAM CLK pin (TA #999236, #1000298): PAIR="A:first:second" before CTS, "B:first:second" on the finished tree.
# 32 pairs, nothing shared, no other cells; types are fixed here and the pairs are dont_touch from now on. Low pulse grows when the first cell falls slowly (CLKINV) and the second rises slowly (INV).
proc pair_add {ca cb} { set rl {}; foreach r [dbGet top.fPlan.rows] { lappend rl [concat [lindex [dbGet $r.box] 0] [dbGet $r.orient]] }; set k 0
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
# clock arrival (late, rising) at chosen flops and at the clock gates of the two memories
proc arrchk {tag} { report_timing -late -to $::sin -max_paths 1 -collection
  foreach g [envd ARRCHK {u_dp/h8_reg u_dp/v8_reg u_dp/o8_reg_* u_dp/h9_reg u_dp/v9_reg u_dp/q9_reg_*}] { set v {}; foreach n [eflops $g] { lappend v [get_property [get_pins $n/CK] arrival_max_rise] }; set v [lsort -real $v]
    if {[llength $v]} {puts "V7 ARR $tag $g flops [llength $v] arrival [lindex $v 0]..[lindex $v end]"} else {puts "V7 ARR $tag $g none"} }
  set v {}; foreach_in_collection q [get_pins -quiet -of [get_cells -quiet -hier -filter "ref_name=~TLATNCA*"] -filter "name==CK"] { if {[regexp {u_m[fg]_clk_gate} [get_object_name $q]]} {lappend v [get_property $q arrival_max_rise]} }; set v [lsort -real $v]
  puts "V7 ARR $tag u_mf/u_mg gates [llength $v] arrival [lindex $v 0]..[lindex $v end]"; flush stdout }
# flops with an earlier clock (EARLY > 0): worst setup into them, worst hold out of them and into them (setup as guide at P, uncertainty 0; hold as in V7 G)
proc earlychk {tag} { set op [lindex [get_property [get_clocks i_clk] period] 0]; set k [expr {$::P-$op+0.1-$::padj}]
  foreach e [envd EARLY {}] { lassign [split $e :] g v; if {$v <= 0} continue; set n [eflops $g]; if {![llength $n]} {puts "V7 EARLYCHK $tag $g no flops"; continue}; set c [get_cells $n]
    puts [format "V7 EARLYCHK %s %s %s flops %d setup-in %+.3f hold-in %+.3f hold-out %+.3f" $tag $g $v [llength $n] [expr {[sl -late -to $c]+$k}] [sl -early -to $c] [sl -early -from $c]] }; flush stdout }
# list of all clock cells (instance, type), walked from the port on the database
proc clkdump {tag} { set q [list [dbGet -p top.nets.name i_clk]]; array set sn {}; set o {}
  while {[llength $q]} { set n [lindex $q 0]; set q [lrange $q 1 end]; if {[info exists sn($n)]} continue; set sn($n) 1
    foreach t [dbGet -e $n.instTerms] { if {![dbGet $t.isInput]} continue; set i [dbGet $t.inst]; set c [dbGet $i.cell.name]; if {[regexp {DFF|^sram|^ANT} $c]} continue
      lappend o "[dbGet $i.name] $c"; foreach u [dbGet -e $i.instTerms] { if {[dbGet $u.isOutput] && [dbGet $u.net] ne "0x0"} {lappend q [dbGet $u.net]} } } }
  set o [lsort -unique $o]; set f [open out/clkcells_$tag.txt w]; puts $f [join $o "\n"]; close $f; puts "V7 CLKCELLS $tag [llength $o]"; if {$tag eq "tree"} {puts "V7 CKLIST out/clkcells_tree.txt"}; flush stdout }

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
puts "V7 MACROS [llength $mac] placed ([llength $img] image, [llength $oth] other)"
deleteRow -all
set k 0; foreach yl $chy { set nr [lindex $rl $k]; createRow -noCheck -site TSM13SITE -area [list 0 $yl $W [expr {$yl+$nr*$RH}]]; incr k }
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
addStripe -nets {VDD VSS} -layer M6 -direction vertical -width 2 -spacing 2 -set_to_set_distance 120 -start_from left -start_offset 52.54 -block_ring_top_layer_limit M6 -block_ring_bottom_layer_limit M4 -padcore_ring_top_layer_limit M8 -padcore_ring_bottom_layer_limit M7
# TA v3 SRAM LEF: VSS ring reachable on M4 only at the macro sides -> one M6 VSS stripe per macro column (v6 recipe)
addStripe -nets {VSS} -layer M6 -direction vertical -width 2 -set_to_set_distance $PX -start_from left -start_offset 11.6 -number_of_sets $NCOL -block_ring_top_layer_limit M6 -block_ring_bottom_layer_limit M4 -padcore_ring_top_layer_limit M8 -padcore_ring_bottom_layer_limit M7
saveDesign DBS/power
verify_drc -limit 200 -report out/fp_geom.rpt
verifyConnectivity -type special -noAntenna -report out/fp_conn.rpt
if {$STOP eq "power"} { puts "V7 STOP power"; exit }
if {$STOP eq "fp"} { puts "V7 STOP fp"; exit }
}
if {$FROM eq "place"} { restore power }
if {$FROM in {fp place}} {
stage place
setPlaceMode -place_global_place_io_pins false
if {[envd PMD ""] ne ""} {setPlaceMode -place_global_max_density $::env(PMD)}
# KEEPSZ "glob ...": data flops that keep the cell type of the netlist (dont_touch on the instance only: no resizing, moving stays allowed, their nets stay free)
if {[envd KEEPSZ ""] ne ""} { set n0 [llength [dbGet -e -p top.insts.dontTouch true]]; foreach g $::env(KEEPSZ) { foreach f [eflops $g] { dbSet [dbGet -p top.insts.name $f].dontTouch true; puts "V7 KEEPSZ $f [dbGet [dbGet -p top.insts.name $f].cell.name] dont_touch [dbGet [dbGet -p top.insts.name $f].dontTouch] status [dbGet [dbGet -p top.insts.name $f].pStatus]" } }
  puts "V7 KEEPSZ instances with dont_touch before $n0 after [llength [dbGet -e -p top.insts.dontTouch true]]" }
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
saveNetlist out/st_place.v -excludeLeafCell
if {$STOP eq "place"} { puts "V7 STOP place"; exit }
}
if {$FROM eq "cts"} { restore place
  # the saved placement keeps the optimisation clock of its own run: load this run's (P+0.08)
  set o0 [lindex [get_property [get_clocks i_clk] period] 0]; if {abs($o0-$::P-0.08) > 0.001} { update_constraint_mode -name func_mode -sdc_files [list [file normalize SCE_apr.sdc]] } }
if {$FROM in {fp place cts}} { puts "V7 OPTCLK from $FROM period [lindex [get_property [get_clocks i_clk] period] 0] unc [lindex [get_property [get_clocks i_clk] setup_uncertainty] 0] P $::P" }
if {$FROM in {fp place cts}} {
stage cts
set_ccopt_property buffer_cells {CLKBUFX2 CLKBUFX3 CLKBUFX4 CLKBUFX6 CLKBUFX8 CLKBUFX12 CLKBUFX16 CLKBUFX20}
set_ccopt_property inverter_cells {CLKINVX4 CLKINVX6 CLKINVX8 CLKINVX12 CLKINVX16 CLKINVX20}
set_ccopt_property use_inverters true
set_ccopt_property clock_gating_cells {TLATNCAX2 TLATNCAX3 TLATNCAX4 TLATNCAX6 TLATNCAX8}
set_ccopt_property leaf_inverter_cells {INVX8 INVX12 INVX16 INVX20}
# CTSINV: inverter family of the tree itself (no swap afterwards when DTGT=0): INV = trunk INVX, leaf INVX;  FLIP = trunk INVX, leaf CLKINVX
if {[envd CTSINV ""] in {INV FLIP}} { set_ccopt_property inverter_cells {INVX4 INVX6 INVX8 INVX12 INVX16 INVX20}
  if {$::env(CTSINV) eq "FLIP"} { set_ccopt_property leaf_inverter_cells {CLKINVX8 CLKINVX12 CLKINVX16 CLKINVX20} }
  puts "V7 CTSINV $::env(CTSINV) trunk [get_ccopt_property inverter_cells] leaf [get_ccopt_property leaf_inverter_cells]" }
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
if {[string match A:* [envd PAIR ""]]} { lassign [split $::env(PAIR) :] - pa pb; pair_add $pa $pb; saveNetlist out/st_pair.v -excludeLeafCell
  # PAIRLEAF=<ns>: CTS treats the pair input as a leaf (INVX driver, as without pairs) and allows for the pair's own delay (idea of 4d44f7ae); timing sees the real pair
  if {[envd PAIRLEAF 0] > 0} { for {set i 0} {$i < [llength $::srams]} {incr i} { set_ccopt_property -pin V7_PAIR_${i}_A/A sink_type stop; set_ccopt_property -pin V7_PAIR_${i}_A/A insertion_delay $::env(PAIRLEAF) }
    puts "V7 PAIRLEAF $::env(PAIRLEAF) sink_type [get_ccopt_property -pin V7_PAIR_0_A/A sink_type] insertion [get_ccopt_property -pin V7_PAIR_0_A/A insertion_delay]" } }
# CCFULL=1: tree with useful skew and datapath optimisation (-cts switches both off)
if {[envd CCFULL 0]} { if {[envd CCSKEW ""] ne ""} {setOptMode -usefulSkewCCOpt $::env(CCSKEW)}
  puts "V7 CCFULL usefulSkew [getOptMode -usefulSkew -quiet] ccopt [getOptMode -usefulSkewCCOpt -quiet]"
  setOptMode -setupTargetSlack [envd STS 0.02]; clock_opt_design } else { clock_opt_design -cts }
# propagated clock from the port, no source latency (TA Q19)
set_interactive_constraint_modes [all_constraint_modes -active]
set_propagated_clock [all_clocks]
set_interactive_constraint_modes {}
groups 1
report_ccopt_clock_trees -file out/cts_trees.rpt
report_ccopt_skew_groups -file out/cts_skew.rpt
puts "V7 OPTCLK cts period [lindex [get_property [get_clocks i_clk] period] 0]"
saveDesign DBS/cts
saveNetlist out/st_cts.v -excludeLeafCell
tsum cts
}
if {$FROM eq "ctsopt"} { restore cts; groups 1 }
if {$FROM in {fp place cts ctsopt}} {
stage duty; if {[string match B:* [envd PAIR ""]]} { lows before; lassign [split $::env(PAIR) :] - pa pb; pair_add $pa $pb }
if {[envd PAIR ""] ne ""} {pair_chk tree}; lows tree; clkdump tree; if {[catch {arrchk tree; earlychk tree} eck]} {puts "V7 ARR error $eck"}; source duty.tcl; tsum duty
stage ctsopt; setOptMode -setupTargetSlack [envd STS 0.02] -holdTargetSlack 0.01
postgroups 1; optDesign -postCTS; saveNetlist out/st_ctsopt_s.v -excludeLeafCell; optDesign -postCTS -hold; postgroups 0; tsum ctsopt; worst ctsopt; lows ctsopt; clkdump ctsopt; if {[catch {arrchk ctsopt; earlychk ctsopt} eck]} {puts "V7 ARR error $eck"}
saveDesign DBS/ctsopt
saveNetlist out/st_ctsopt.v -excludeLeafCell
if {$STOP eq "cts"} { puts "V7 STOP cts"; exit }
}
if {$FROM eq "route"} { restore ctsopt }
if {$FROM in {fp place cts ctsopt route}} {
# slew limit on long signal nets before routing (4d44f7ae); only when the file LONGSLEW.on exists in the run directory
if {[file exists LONGSLEW.on]} { set ::env(LONGSLEW) 0.35; set ::env(LONGLEN) 300; source longslew.tcl }
# long nets from flops to SRAM address / data pins get strong buffers before routing; only when longnet.tcl was put into the run directory
if {[file exists longnet.tcl]} { source longnet.tcl }
stage route
setNanoRouteMode -routeWithTimingDriven false -routeWithSiDriven true -routeInsertAntennaDiode true -routeAntennaCellName ANTENNA -drouteFixAntenna true -drouteEndIteration 40
routeDesign
setExtractRCMode -engine postRoute -coupled true; si_on; extractRC; tsum route; puts "V7 DRC route [ndrc]"
saveDesign DBS/route
saveNetlist out/st_route.v -excludeLeafCell
if {$STOP eq "route"} { puts "V7 STOP route"; exit }
}
if {$FROM in {icvfix finish}} { restore pr; set gx 0; for {set k 0} {$k < 60} {incr k} { if {![catch {reset_path_group -name arx_$k}]} {incr gx}; catch {resetPathGroupOptions arx_$k} }; puts "V7 ARRX group names cleared after restore: $gx"; saveNetlist out/st_pr.v -excludeLeafCell; setExtractRCMode -engine postRoute -coupled true; si_on; set_analysis_view -setup {av_max} -hold {av_min av_max}; set ::padj [expr {[envd POSTP 1] ? 0.08 : 0.0}]
  source qnfix.tcl; if {$FROM eq "icvfix"} { stage icvfix; source icvfix.tcl } }
if {$FROM ni {icvfix finish}} {
if {$FROM eq "post"} { restore route }
if {$FROM eq "repost"} { restore pr }  ; # finished layout, optimised again at another P (crosstalk depends on the period)
stage postroute_opt
setExtractRCMode -engine postRoute -coupled true; si_on; groups 1; real_period; tsum post0
# SRAMs' low pulse: post-route optimisation resizes clock cells and undoes the duty step. Keep every clock cell from the port to the SRAM CLK pins as it is.
proc ckpath {} { array set nn {}; foreach s $::srams { set pin [get_pins $s/CLK]
  for {set k 0} {$k < 60} {incr k} { set d [get_pins -quiet -of_objects [get_nets -of_objects $pin] -filter "direction==out"]; if {[sizeof_collection $d] != 1} break
    set c [get_cells -of_objects $d]; set n [get_object_name $c]; set nn($n) 1; set pin [get_pins -quiet -of_objects $c -filter "direction==in&&is_clock_pin==true"]
    if {[sizeof_collection $pin] != 1} { set pin [get_pins -quiet -of_objects $c -filter "direction==in"]; if {[string match V7_PAIR_* $n]} {set pin [get_pins $n/A]}; if {[sizeof_collection $pin] != 1} break } } }; return [array names nn] }
if {[envd CKKEEP 1]} { set ckn [ckpath]; foreach n $ckn { dbSet [dbGet -p top.insts.name $n].dontTouch true }
  puts "V7 CKKEEP [llength $ckn] clock cells to the SRAMs kept, dont_touch set on [llength [lsearch -all -exact [lmap n $ckn {dbGet [dbGet -p top.insts.name $n].dontTouch}] true]]"
  set ckm [lmap n $ckn {dbGet [dbGet -p top.insts.name $n].cell.name}] }
set_analysis_view -setup {av_max} -hold {av_min av_max}
setOptMode -setupTargetSlack [envd STS 0.02] -holdTargetSlack 0.01
# ARRM (ns, 0 = off): extra setup margin during repair on the data pins and write enables (clock-gate E) of the arrays in ARRG (default u_kg): in simulation unknown first-pass keys arrive about 0.09 later than STA says.
# The normal groups carry padj, so this one gets padj - ARRM. Removed again below, before the final measurement. While it is on, "V7 G" and "V7 LOOP" include the margin.
if {[envd ARRM 0] > 0} { set ac {}; set ae {}; foreach ag [envd ARRG u_kg] { foreach x [concat [eflops *$ag/mem_reg*] [eflops *${ag}_mem_reg*]] { if {![regexp {clk_gate} $x]} {lappend ac $x} }
    foreach_in_collection p [icgpins] { set n [get_object_name $p]; if {[string match "*$ag?clk_gate_mem_reg*" $n]} {lappend ae $n} } }
  set ::ad [get_pins -quiet -of_objects [get_cells $ac] -filter "direction==in&&is_clock_pin==false"]; set nd [sizeof_collection $::ad]; if {[llength $ae]} {set ::ad [add_to_collection $::ad [get_pins $ae]]}
  proc arw {} { expr {[sl -late -to $::ad]+$::P-[lindex [get_property [get_clocks i_clk] period] 0]+0.1-$::padj} }
  set a0 [arw]; group_path -name arrd -from [all_registers] -to $::ad; setPathGroupOptions arrd -effortLevel high -slackAdjustment [expr {$::padj-[envd ARRM 0]}]
  puts [format "V7 ARRM %s on %d data pins and %d enable pins of %s, worst before %+.3f, with the group %+.3f" [envd ARRM 0] $nd [llength $ae] [envd ARRG u_kg] $a0 [arw]]
  if {abs($a0-[arw]-[envd ARRM 0]) > 0.02} {puts "V7 ARRM WARNING the margin does not show in the slack"}; flush stdout }
# ARRX=1: margin per pin and edge for a late unknown value (X). An X arrives as late as a rise but is checked with the setup limit of a fall, or the other way round, so the edge needs
# STA slack >= longer limit - shorter limit (same formula as tb/xgate/xmargin.py). Limits are read here from this layout; pins are sorted into groups in steps of 0.015. Pins: ARRXP (flops), with ARRXE=1 also the clock-gate enables of u_kg. ARRXS: required margin on top.
if {[envd ARRX 0]} { set ac {}; foreach g [envd ARRXP {u_dp/u_kg/mem_reg*}] { set n [eflops $g]; puts "V7 ARRX $g [llength $n] flops"; foreach x $n {if {![regexp {clk_gate} $x]} {lappend ac $x}} }
  set ac [lsort -unique $ac]; set ::xd [get_pins -quiet -of_objects [get_cells $ac] -filter "direction==in&&is_clock_pin==false"]; set ae {}; foreach_in_collection p [icgpins] { set n [get_object_name $p]; if {[envd ARRXE 0] && [string match "*u_kg?clk_gate_mem_reg*" $n]} {lappend ae $n} }
  if {[llength $ae]} {set ::xd [add_to_collection $::xd [get_pins $ae]]}
  proc xread {} { foreach e {rise fall} { upvar 1 X$e X; array unset X; foreach_in_collection p [report_timing -collection -late -to_$e $::xd -max_paths 20000 -nworst 1] { set X([get_object_name [get_property $p capturing_point]]) [list [get_property $p slack] [get_property $p setup]] } } }
  xread; array unset B; set xw 99.0; set xn 0; set k0 [expr {$::P-[lindex [get_property [get_clocks i_clk] period] 0]+0.1-$::padj}]
  # group_path takes whole pins, not edges: both edges of a pin get the larger margin, also the one that would need less
  foreach n [array names Xrise] { if {![info exists Xfall($n)]} continue; set dd [expr {[lindex $Xfall($n) 1]-[lindex $Xrise($n) 1]}]
    foreach {d sk} [list [expr {max(0,$dd)}] [lindex $Xrise($n) 0] [expr {max(0,-$dd)}] [lindex $Xfall($n) 0]] { set m [expr {$sk+$k0-$d-[envd ARRXS 0.03]}]; if {$m < 0} {incr xn}; if {$m < $xw} {set xw $m; set xp $n} }
    lappend B([expr {int(ceil((abs($dd)+[envd ARRXS 0.03])/0.015))}]) $n }
  puts [format "V7 ARRX %d pins, %d edges short of setup difference + [envd ARRXS 0.03] at P, worst %+.3f %s" [array size Xrise] $xn $xw $xp]; set ::xg {}
  foreach b [lsort -dictionary [array names B]] { set k $b; set g arx_$k; set mg [expr {0.015*$k}]; set c [get_pins $B($b)]; set s0 [sl -late -to $c]
    group_path -name $g -from [all_registers] -to $c; setPathGroupOptions $g -effortLevel high -slackAdjustment [expr {$::padj-$mg}]; lappend ::xg $g; set s1 [sl -late -to $c]
    puts [format "V7 ARRX %s margin %.3f on %d pins, slack %+.3f with the group %+.3f%s" $g $mg [llength $B($b)] [expr {$s0+$k0}] [expr {$s1+$k0}] [expr {abs($s0-$s1-$mg)>0.02 ? " WARNING the margin does not show" : ""}]] }; flush stdout }
# POKEEP: instances (globs) the post-route repair must not delete or resize (dont_touch stays, as for the clock cells). POMARG="from>to:margin ...": temporary extra setup margin on these flop groups, removed before the final measurement.
set ::pok {}; foreach g [envd POKEEP {}] { set k 0; foreach i [dbGet -e -p top.insts.name $g] { if {[dbGet $i.dontTouch] eq "true"} continue; dbSet $i.dontTouch true; lappend ::pok [dbGet $i.name]; incr k; puts "V7 POKEEP [dbGet $i.name] [dbGet $i.cell.name]" }; puts "V7 POKEEP glob $g: $k cells[expr {$k ? {} : { WARNING none}}]" }
set ::pom {}; foreach e [envd POMARG {}] { regexp {^(.*)>(.*):(.*)$} $e -> pf pt pm; set cf [get_cells [eflops $pf]]; set ct [get_cells [eflops $pt]]; set g pom_[llength $::pom]; set s0 [sl -late -from $cf -to $ct]
  group_path -name $g -from $cf -to $ct; setPathGroupOptions $g -effortLevel high -slackAdjustment [expr {$::padj-$pm}]; lappend ::pom $g; set s1 [sl -late -from $cf -to $ct]
  puts [format "V7 POMARG %s flops %d > %d margin %s slack %+.3f with the group %+.3f%s" $g [sizeof_collection $cf] [sizeof_collection $ct] $pm $s0 $s1 [expr {abs($s0-$s1-$pm)>0.02 ? " WARNING the margin does not show" : ""}]] }; flush stdout
for {set i 0} {$i < [envd PASSES 2]} {incr i} { saveNetlist out/st_prepro$i.v -excludeLeafCell; optDesign -postRoute -setup -hold; saveNetlist out/st_pro$i.v -excludeLeafCell; saveDesign DBS/pass[expr {$i+1}]; tsum pro$i }
# POEDIT "inst:cell ...": single data cells changed before the unused-QN step (e.g. the last DFFX2 to Q-only flops, so that no inverter is put behind one of them)
if {[envd POEDIT ""] ne ""} { setEcoMode -reset; setEcoMode -honorDontTouch true -updateTiming false -refinePlace true
  foreach e [envd POEDIT {}] { regexp {^(.*):([^:]+)$} $e -> pi pc; set po [dbGet [dbGet -p top.insts.name $pi].cell.name]; ecoChangeCell -inst $pi -cell $pc; puts "V7 POEDIT $pi $po > [dbGet [dbGet -p top.insts.name $pi].cell.name]" }
  ecoRoute; extractRC; setEcoMode -reset; tsum poedit }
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
  if {[wns]+$gk < 0 || [hwns] < 0} { saveNetlist out/st_preloop$k.v -excludeLeafCell; optDesign -postRoute -setup -hold; saveNetlist out/st_loop$k.v -excludeLeafCell }
}
if {$bk >= 0 && $bk < $k} { set d [ndrc]; set w [expr {[wns]+$gk}]; set h [hwns]
  if {[better $bd $bw $bh $d $w $h]} { puts "V7 LOOPBEST restore loop $bk"; freeDesign; restore pr_best; setExtractRCMode -engine postRoute -coupled true; si_on; set_analysis_view -setup {av_max} -hold {av_min av_max} } }
if {[envd ARRX 0]} { foreach g $::xg { resetPathGroupOptions $g; reset_path_group -name $g }; groups 1; puts "V7 ARRX groups removed" }
if {[envd ARRM 0] > 0} { resetPathGroupOptions arrd; reset_path_group -name arrd; groups 1; puts "V7 ARRM group removed" }
if {[llength $::pok]} {puts "V7 POKEEP [llength $::pok] cells, still there [llength [lsearch -all -not -exact [lmap n $::pok {dbGet -e -p top.insts.name $n}] {}]]"}
if {[llength $::pom]} { foreach g $::pom { resetPathGroupOptions $g; reset_path_group -name $g }; groups 1; puts "V7 POMARG groups removed" }
puts "V7 QN unused after opt: [qnunused]"
tsum loopend; worst loopend 100
if {[envd CKKEEP 1]} { set ch 0; foreach n $ckn m $ckm { set p [dbGet -e -p top.insts.name $n]; if {$p eq "" || [dbGet $p.cell.name] ne $m} {incr ch} }; puts "V7 CKKEEP changed $ch of [llength $ckn]" }
saveDesign DBS/pr
saveNetlist out/st_pr.v -excludeLeafCell
if {$STOP eq "post"} { puts "V7 STOP post"; exit }
}
stage finish
source finish.tcl
