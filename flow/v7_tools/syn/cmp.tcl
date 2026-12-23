# compare candidates: slack per block (endpoint), out of the SRAM capture flops, into the SRAM control flops, through chosen registers (THRU globs), and how many endpoints sit near the target
# env NL = .../02_SYN   use: dc_shell -f cmp.tcl ; lines start with CMP
set_app_var sh_enable_page_mode false
read_file -format ddc $::env(NL)/Netlist/SCE_syn.ddc
current_design SCE; link; source $::env(NL)/SCE_dc.sdc
set R [all_registers -edge_triggered]
proc sel {g} { filter_collection $::R "full_name=~$g" }
proc din {c} { get_pins -quiet -of_objects $c -filter "pin_direction==in && name!=CK && name!=CLK && name!=ECK" }
proc ck {c} { get_pins -quiet -of_objects $c -filter "name==CK || name==CLK" }
proc one {tag args} { set q [eval get_timing_paths $args]; if {![sizeof_collection $q]} {puts "CMP [format %-26s $tag] no path"; return}
  puts "CMP [format {%-26s %+.3f  %s -> %s} $tag [get_attribute $q slack] [get_object_name [get_attribute $q startpoint]] [get_object_name [get_attribute $q endpoint]]]" }
one all
foreach b {u_dp u_bt u_meet} { set c [sel "$b*"]; if {[sizeof_collection $c]} {one "into $b" -to [din $c]} }
one "into top" -to [din [filter_collection $R "full_name!~u_dp* && full_name!~u_bt* && full_name!~u_meet*"]]
set e [get_pins -quiet -of_objects [get_cells -quiet -hierarchical -filter "ref_name=~TLATNCA*"] -filter "name==E"]; one "clock-gate enables" -to $e
foreach g {qr_reg* wq_reg* u_bt/q_reg*} { set c [sel $g]; if {[sizeof_collection $c]} {one "from $g" -from [ck $c]} else {puts "CMP from $g: no flops"} }
foreach g {icen_reg* ia_reg* iwen_reg* pcn_reg* wcen_reg*} { set c [sel $g]; if {[sizeof_collection $c]} {one "into $g" -to [din $c]} }
foreach g [split [expr {[info exists ::env(THRU)] ? $::env(THRU) : ""}]] { set c [sel $g]; if {[sizeof_collection $c]} {one "from $g" -from [ck $c]; one "into $g" -to [din $c]} else {puts "CMP $g: no flops"} }
set w [get_attribute [get_timing_paths] slack]
foreach d {0.02 0.05 0.10} { puts "CMP endpoints within $d of the worst: [sizeof_collection [get_timing_paths -max_paths 20000 -nworst 1 -slack_lesser_than [expr {$w+$d}]]]" }
# against the compile target (slack TGT, default 0.300 = margin 0.40 - 0.10 at CYCLE 2.30): total shortfall and endpoints short of it
set tg [expr {[info exists ::env(TGT)] ? $::env(TGT) : 0.299}]; set n 0; set t 0.0
foreach_in_collection q [get_timing_paths -max_paths 40000 -nworst 1 -slack_lesser_than $tg] { incr n; set t [expr {$t+[get_attribute $q slack]-$tg}] }
puts [format "CMP short of target %.3f: %d endpoints, total %.2f ns" $tg $n $t]
# data nets with more than 64 loads (clock nets left out by name of the driver)
redirect -variable fo {report_net_fanout -threshold 65 -nosplit}
foreach l [split $fo \n] { if {[regexp {^(\S+)\s+(\d+)\s.*\s(\S+/\S+|\S+)\s*$} $l -> n k d] && ![regexp {/ECK$|LTIE} $d]} {puts "CMP FO $k $n $d"} }
puts "CMP FO lines in report [llength [split $fo \n]]"
exit
