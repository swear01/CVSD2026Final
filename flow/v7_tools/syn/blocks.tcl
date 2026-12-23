# per-block timing of a finished run (cwd = 02_SYN): worst slack for every block pair, and the worst path into each endpoint glob in PPG
set search_path ". ../sram_1024x8_t13 ../sram_8192x8_t13 $search_path"
set target_library "slow.db"
set link_library "* slow.db sram_1024x8_t13_slow_syn.db sram_8192x8_t13_slow_syn.db dw_foundation.sldb"
read_ddc Netlist/SCE_syn.ddc
current_design SCE
link
source SCE_dc.sdc
set R [all_registers -edge_triggered]
proc D {c} { get_pins -quiet -of_objects $c -filter "direction==in && name!=CK && name!=CLK" }
proc C {c} { get_pins -quiet -of_objects $c -filter "name==CK || name==CLK" }
foreach a {bt meet dp top} { set S($a) [filter_collection $R [expr {$a eq "top" ? "full_name!~u_bt* && full_name!~u_meet* && full_name!~u_dp*" : "full_name=~u_$a*"}]] }  ;# DC may flatten a block (u_meet/x -> u_meet_x)
foreach a {bt meet dp top} { foreach b {bt meet dp top} { set p [get_timing_paths -from [C $S($a)] -to [D $S($b)] -max_paths 20000 -slack_lesser_than 0]
  set n 0; set w 0; set t 0; foreach_in_collection x $p {incr n; set s [get_attribute $x slack]; set t [expr {$t+$s}]; if {$s < $w} {set w $s; set sp [get_object_name [get_attribute $x startpoint]]; set ep [get_object_name [get_attribute $x endpoint]]}}
  if {$n} {puts [format "BLK %-4s -> %-4s n %5d wns %+.3f tns %8.1f  %s -> %s" $a $b $n $w $t $sp $ep]} } }
foreach g $env(PPG) { set c [filter_collection $R "full_name=~$g || full_name=~[string map {/ _} $g]"]; if {![sizeof_collection $c]} {puts "EP  $g none"; continue}
  foreach_in_collection x [get_timing_paths -to [D $c] -max_paths 1] { puts [format "EP  %-22s %+.3f from %s to %s" $g [get_attribute $x slack] [get_object_name [get_attribute $x startpoint]] [get_object_name [get_attribute $x endpoint]]] } }
exit
