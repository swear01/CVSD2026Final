# trace.tcl SCRIPT : run a DC script with stub commands and print the compile recipe (commands from uniquify to the first report that change the design)
proc rec {c a} { global on
 if {$c eq "uniquify"} {set on 1}
 if {[string match report_* $c]} {set on 0}
 if {$on && ![regexp {^(get_|all_|filter_|sizeof_|remove_from_collection$|current_design$|set_host_options$)} $c]} {lappend ::log [string trim "$c [join $a { }]"]}
 return "<$c [join $a { }]>" }
set on 0; set log {}
proc unknown {c args} { set r {}; foreach x $args {lappend r [expr {[string is double -strict $x] ? $x + 0.0 : $x}]}; rec $c $r }
proc sizeof_collection {args} { return 1 }
proc link {} { return 1 }
rename source _source
proc source {args} { return 1 }
rename puts _puts
proc puts {args} {}
rename exit _exit
proc exit {args} { return -code return }
set search_path .; set env(NSRAM) 1
if {[catch {_source [lindex $argv 0]} e]} { _puts stderr "trace: $e"; _exit 1 }
if {![llength $log]} { _puts stderr "trace: nothing recorded"; _exit 1 }
_puts [join $log \n]
_exit 0
