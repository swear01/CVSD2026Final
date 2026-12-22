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
