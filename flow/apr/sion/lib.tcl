# ECO1550b common (measurement = in-session create_clock; saves only via csave with CYCLE-only TA SDC)
proc envd {k d} { expr {[info exists ::env($k)] && $::env($k) ne "" ? $::env($k) : $d} }
proc setup {db} { restoreDesign DBS/$db.dat SCE
  setMultiCpuUsage -localCpu [envd CPUS 4]
  setAnalysisMode -analysisType onChipVariation -cppr both
  setExtractRCMode -engine postRoute; source $::env(SIHOME)/a76.tcl; a1_enable score_setup; extractRC
  setNanoRouteMode -routeAllowPinAsFeedthrough false
  foreach c {TIEHI TIELO} {setDontUse $c true}
  set ::dsr [dbGet [dbGet -p2 top.insts.cell.name sram_1024x8_t13].name]
  setEcoMode -batchMode false -LEQCheck false -honorDontTouch false -honorDontUse false -honorFixedStatus false -refinePlace false -updateTiming true }
proc g2per {per} { set ::curper $per
  set_interactive_constraint_modes [all_constraint_modes -active]
  create_clock [get_ports {i_clk}] -name i_clk -period $per -waveform [list 0 [expr {$per/2.0}]]
  set_clock_uncertainty 0 [get_clocks i_clk]
  set_propagated_clock [all_clocks]; set_interactive_constraint_modes {}; set_analysis_view -setup {av_max} -hold {av_max} }
proc gp {p k} { get_object_name [get_property $p $k] }
proc r2rp {} { report_timing -late -from [all_registers] -to [all_registers] -max_paths 100000 -nworst 1 -unique_pins -max_slack 0 -collection }
proc r2rw {} { get_property [report_timing -late -from [all_registers] -to [all_registers] -max_paths 1 -collection] slack }
proc r2rs {} { set n 0; set t 0.0; foreach_in_collection p [r2rp] { incr n; set t [expr {$t+[get_property $p slack]}] }; list [r2rw] $n $t }
proc icge {} { set p [report_timing -late -to [get_pins -of [get_cells -hier -filter "ref_name=~TLATNCA*"] -filter "name==E"] -max_paths 1 -collection]; expr {[sizeof_collection $p] ? [get_property $p slack] : 99} }
proc sramin {} { set sp [get_pins -of_objects [get_cells $::dsr] -filter "direction==in&&lib_pin_name!=CLK"]; get_property [report_timing -late -to $sp -max_paths 1 -collection] slack }
proc tbo {} { expr {$::curper - [get_property [report_timing -late -to [all_outputs] -max_paths 1 -collection] arrival]} }
proc low {} { set m 9; foreach s $::dsr { set c [get_pins $s/CLK]; set l [expr {$::curper + [get_property $c arrival_max_rise] - [get_property $c arrival_max_fall]}]; if {$l < $m} {set m $l} }; return $m }
proc hm {} { set r {}; foreach v {av_max av_min} { set_analysis_view -setup {av_max} -hold [list $v]; lappend r [get_property [report_timing -early -max_paths 1 -collection] slack] }; set_analysis_view -setup {av_max} -hold {av_max}; return $r }
proc cover {} { set w 99; set we -; foreach_in_collection dp [get_pins -quiet pd_reg_*/D] { set e [get_object_name $dp]; set rp [report_timing -late -fall_to [get_pins $e] -max_paths 1 -collection]; if {![sizeof_collection $rp]} continue; set d [get_pins $e]; set c [expr {[get_property $rp required_time] - max([get_property $d arrival_max_rise],[get_property $d arrival_max_fall])}]; if {$c < $w} {set w $c; set we $e} }; list $w $we }
proc line {tag} { lassign [r2rs] w n t; lassign [hm] h1 h2; lassign [cover] cv cve
  puts [format "E %s @%.3f r2r %+.4f n %d tns %.3f icgE %+.4f sramin %+.4f hold %+.4f/%+.4f tbout %+.4f low %.4f cover %+.4f %s" $tag $::curper $w $n $t [icge] [sramin] $h1 $h2 [tbo] [low] $cv $cve]; flush stdout }
proc dump {f} { set fh [open $f w]
  foreach_in_collection p [r2rp] { puts $fh [format "R2R %.4f %s %s" [get_property $p slack] [gp $p launching_point] [gp $p capturing_point]] }
  set ie [get_pins -of [get_cells -hier -filter "ref_name=~TLATNCA*"] -filter "name==E"]
  foreach_in_collection p [report_timing -late -to $ie -max_paths 1000 -nworst 1 -unique_pins -max_slack 0.0 -collection] { puts $fh [format "ICGE %.4f %s %s" [get_property $p slack] [gp $p launching_point] [gp $p capturing_point]] }
  set sp [get_pins -of_objects [get_cells $::dsr] -filter "direction==in&&lib_pin_name!=CLK"]
  foreach_in_collection q $sp { set pp [report_timing -late -to $q -max_paths 1 -collection]; if {[sizeof_collection $pp] && [get_property $pp slack] < 0} { puts $fh [format "SRAMIN %.4f %s %s" [get_property $pp slack] [gp $pp launching_point] [get_object_name $q]] } }
  close $fh }
proc qarc {tag} { set s out/q_$tag.sdf; write_sdf -max_view av_max -min_view av_max $s; puts "E $tag QARC [exec python3 -I $::env(HOME)/.local/state/eco1550b/kit/qarc.py $s]" }
proc ant {} { catch {verifyProcessAntenna -report out/ant.rpt -error 1000000}; set f [open out/ant.rpt]; set s [read $f]; close $f; expr {[regexp {Total number of process antenna violations: (\d+)} $s -> n] ? $n : 0} }
proc verify {tag} { set a [ant]; clearDrc; catch {checkPlace out/cp_$tag.rpt}; set cp [exec sh -c "grep -q 'No violations found' out/cp_$tag.rpt && echo 0 || echo X"]; clearDrc
  verify_drc -limit 1000 -report out/drc_$tag.rpt; set dr [llength [dbGet -e top.markers]]; clearDrc
  verifyConnectivity -type all -error 1000 -warning 1000 -report out/conn_$tag.rpt; set cn [llength [dbGet -e top.markers]]; clearDrc
  puts "E $tag VERIFY antenna $a place $cp drc $dr conn $cn"; flush stdout; return [expr {$a==0 && $cp eq "0" && $dr==0 && $cn==0}] }
proc csave {n per} { set s [open SCE_apr.sdc]; set t [read $s]; close $s
  if {![regsub -line {^set CYCLE \S+} $t "set CYCLE $per" t]} {error "no CYCLE"}; set s [open SCE_apr.sdc w]; puts -nonewline $s $t; close $s
  update_constraint_mode -name func_mode -sdc_files [list SCE_apr.sdc]
  set_interactive_constraint_modes [all_constraint_modes -active]
  set_propagated_clock [all_clocks]; set_interactive_constraint_modes {}
  set_analysis_view -setup {av_max} -hold {av_min av_max}
  set u NA; catch {set u [get_property [get_clocks i_clk] setup_uncertainty]}
  puts "E CSAVE $n period [get_property [get_clocks i_clk] period] unc $u setup {[all_setup_analysis_views]} hold {[all_hold_analysis_views]}"
  saveDesign DBS/$n }
