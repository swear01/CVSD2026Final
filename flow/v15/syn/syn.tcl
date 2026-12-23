# [course template lines removed]
link

# [course template lines removed]

### YOU CAN ONLY MODIFY HERE ###
set_host_options -max_cores 3
# [course template lines removed]
set_dont_use [get_lib_cells */TLATNTSCA*]
set_clock_gating_style -sequential_cell latch -positive_edge_logic {integrated:TLATNCAX12} -control_point none -minimum_bitwidth 4 -max_fanout 32
set nog [get_cells -quiet -hierarchical -filter "full_name=~u_meet/* && is_sequential==true"]
if {[sizeof_collection $nog]} {set_clock_gating_objects -exclude $nog}
# duplicated launch flip-flops stay separate, one per SRAM (TA #998922)
foreach g {icen_reg*} { set c [get_cells -quiet -hierarchical $g]; if {[sizeof_collection $c]} {set_register_merging $c false}; puts "NOMERGE $g [sizeof_collection $c]" }
# [course template lines removed]
set_critical_range 0.40 [current_design]
# stricter setup uncertainty during compile only, back to the course value below (TA A51, A75)
set_clock_uncertainty -setup 0.400 [get_clocks i_clk]
# one path group per block during compile: priority only, removed before the reports (TA #999695)
set blk {u_bt u_meet u_dp}
foreach b $blk { set q [filter_collection [all_registers -edge_triggered] "full_name=~$b/*"]
  set d [get_pins -quiet -of_objects $q -filter "direction==in"]; puts "GROUP $b regs [sizeof_collection $q] pins [sizeof_collection $d]"
  group_path -name g_$b -to $d -critical_range 0.40 }
set xq [filter_collection [all_registers -edge_triggered] "full_name=~Xp_reg*"]; set xd [get_pins -quiet -of_objects $xq -filter "direction==in"]; puts "GROUP Xp regs [sizeof_collection $xq] pins [sizeof_collection $xd]"
if {[sizeof_collection $xq] != 192} {puts "FATAL Xp"; exit 3}
group_path -name g_xp -to $xd -critical_range 0.40 -weight 1
group_path -name g_rst -from [get_ports i_rst] -critical_range 0.40
lappend blk xp rst
compile_ultra -gate_clock -timing_high_effort_script
# temporary set_max_delay on the clock-gate enable pins: period minus margin, only during the incremental compiles (TA #992211, #999703).
# The log proves that every affected path gets stricter (also from input ports) and that nothing is left afterwards; otherwise DC stops before anything is written.
proc icge_pins {} { set c [get_cells -quiet -hierarchical -filter "ref_name=~TLATNCA*"]; if {![sizeof_collection $c]} {return $c}; return [get_pins -quiet -of_objects $c -filter "name==E"] }
proc icge_slacks {pins {from ""}} { set n [sizeof_collection $pins]; array set m {}
  if {$from eq ""} {set ps [get_timing_paths -delay_type max -nworst 1 -max_paths $n -to $pins]} else {set ps [get_timing_paths -delay_type max -nworst 1 -max_paths $n -from $from -to $pins]}
  foreach_in_collection p $ps { set k [get_object_name [get_attribute $p endpoint]]; set s [get_attribute $p slack]; if {[string is double -strict $s] && (![info exists m($k)] || $s < $m($k))} {set m($k) $s} }
  return [array get m] }
proc icge_stop {t} { puts "ICGE FATAL $t"; exit 3 }
proc icge_on {margin} { set e [icge_pins]; set n [sizeof_collection $e]; if {!$n} {icge_stop "no clock gates"}
  set t [get_attribute [get_clocks i_clk] period]; set in [remove_from_collection [all_inputs] [get_ports i_clk]]
  array set a0 [icge_slacks $e]; array set i0 [icge_slacks $e $in]
  set_max_delay [expr {$t-$margin}] -to $e
  array set a1 [icge_slacks $e]; array set i1 [icge_slacks $e $in]
  foreach {w x y} {all a0 a1 inputs i0 i1} { upvar 0 $x b $y c; set d {}
    foreach k [array names b] { if {![info exists c($k)]} {icge_stop "$w: $k lost its path"}; lappend d [expr {$c($k)-$b($k)}] }
    set d [lsort -real $d]; if {[llength $d] && [lindex $d end] > -0.001} {icge_stop "$w: a path did not get stricter by [lindex $d end]"}
    puts "ICGE STRICTER from $w: pins $n checked [llength $d] slack change [lindex $d 0] .. [lindex $d end] (max_delay [expr {$t-$margin}], period $t, margin $margin)" }
  if {[array size a0] != $n} {puts "ICGE NOTE [expr {$n-[array size a0]}] enable pins have no timed path (constant enable)"} }
proc icge_off {} { set e [icge_pins]; reset_path -to $e; write_sdc -version 1.8 ./icge_check.sdc; set f [open ./icge_check.sdc]; set s [read $f]; close $f
  if {![regexp {create_clock} $s]} {icge_stop "check SDC is empty"}
  set n [regexp -all {set_max_delay} $s]; if {$n} {icge_stop "$n set_max_delay left"}
  puts "ICGE REMOVED pins [sizeof_collection $e] set_max_delay left in the SDC: 0" }
icge_on 0.35
set_critical_range 0.05 [current_design]
compile_ultra -incremental
compile_ultra -incremental -area_high_effort_script
# hold on paths from ungated to clock-gated flops: stricter than the course check, removed before the reports (TA A44, A154)
proc v7_hold {} {
  set eck [get_pins -quiet -hierarchical -filter "name==ECK"]; if {![sizeof_collection $eck]} {puts "V7SYN HOLD no ICG"; return}
  set gated [filter_collection [get_cells -quiet -of_objects [all_fanout -flat -endpoints_only -from $eck]] "is_sequential==true && ref_name!~TLAT*"]
  set free [remove_from_collection [filter_collection [all_registers -edge_triggered] "ref_name!~TLAT* && ref_name!~sram*"] $gated]
  puts "V7SYN HOLD free [sizeof_collection $free] gated [sizeof_collection $gated]"
  set_min_delay 0.55 -from $free -to $gated
}
v7_hold
compile -incremental_mapping -only_hold_time
reset_path -from [all_registers] -to [all_registers]
# [course template lines removed]
icge_off
foreach b $blk { remove_path_group g_$b }
### END MODIFIABLE ###

# [course template lines removed]

exit
