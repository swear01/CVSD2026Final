set custom {reg2reg r2o ICGE SRAMQ_L WINB}
proc audit_groups {phase {clean 0}} {
 reportPathGroupOptions > out/$phase.options
 report_path_groups > out/$phase.groups
 set names {}
 foreach_in_collection g [get_path_groups -include_internal_groups *] {lappend names [get_object_name $g]}
 puts "A2 GROUPS $phase names=$names"
 set f [open out/$phase.options r];set opts [read $f];close $f
 if {$clean} {
  foreach g $::custom {
   if {$g in $names || [regexp "\\| +$g +\\|" $opts]} {error "A80 $phase residual $g"}
  }
 }
}
proc purge {} {
 foreach g $::custom {resetPathGroupOptions $g; reset_path_group -name $g}
 audit_groups clean 1
}
proc check_si {tag} {
 set s [getDelayCalMode -SIAware -quiet];set c [getExtractRCMode -coupled -quiet]
 puts "A2 SI $tag si=$s coupled=$c setup=[getSIMode -setup_slack -quiet] hold=[getSIMode -hold_slack -quiet] reselection=[getSIMode -si_reselection -quiet] period=[get_property [get_clocks i_clk] period]"
 if {!$s || !$c} {error "SI failed $tag"}
}
