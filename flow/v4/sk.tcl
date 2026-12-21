# skew candidates: per launch flop of violating r2r paths -> n, sum, own input slack, own output slack; per capture -> output slack
proc cs {args} { set c [eval report_timing -max_paths 1 -collection $args]; expr {[sizeof_collection $c] ? [get_property $c slack] : 9} }
proc inslk {f} { set m 9; foreach_in_collection q [get_pins -of_objects [get_cells $f] -filter "direction==in"] { set n [get_object_name $q]; if {[file tail $n] in {CK CLK RN SN}} continue; set v [cs -late -to $n]; if {$v < $m} {set m $v} }; return $m }
proc inhld {f} { set m 9; foreach_in_collection q [get_pins -of_objects [get_cells $f] -filter "direction==in"] { set n [get_object_name $q]; if {[file tail $n] in {CK CLK RN SN}} continue; set v [cs -early -to $n]; if {$v < $m} {set m $v} }; return $m }
array unset L; array unset C; set fh [open out/skew.tsv w]
foreach_in_collection p [report_timing -late -from [all_registers] -to [all_registers] -max_paths 3000 -nworst 1 -unique_pins -max_slack 0.003 -collection] {
  set s [get_property $p slack]; set l [file dirname [get_object_name [get_property $p launching_point]]]; set c [file dirname [get_object_name [get_property $p capturing_point]]]
  lappend L($l) $s; lappend C($c) $s }
foreach l [array names L] { set m [dbGet [dbGet -p top.insts.name $l].cell.name]; if {[string match sram* $m]} continue
  puts $fh [format "L\t%s\t%s\tn%d\tsum%.3f\tmin%.3f\tin%+.3f\tfhold%+.3f" $l $m [llength $L($l)] [expr [join $L($l) +]] [lindex [lsort -real $L($l)] 0] [inslk $l] [cs -early -from [get_pins $l/CK]]] }
foreach l [array names C] { set m [dbGet [dbGet -p top.insts.name $l].cell.name]; if {[string match sram* $m] || [string match TLAT* $m]} continue
  puts $fh [format "C\t%s\t%s\tn%d\tsum%.3f\tmin%.3f\tout%+.3f\tinhold%+.3f" $l $m [llength $C($l)] [expr [join $C($l) +]] [lindex [lsort -real $C($l)] 0] [cs -late -from [get_pins $l/CK]] [inhld $l]] }
close $fh
