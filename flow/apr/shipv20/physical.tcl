proc ant {} {
    verifyProcessAntenna -report out/ant.rpt -error 1000000
    set f [open out/ant.rpt]
    set body [read $f]
    close $f
    if {[regexp {Total number of process antenna violations: (\d+)} $body -> n]} {return $n}
    if {[regexp -nocase -line {^No Violations Found[. ]*$} $body]} {return 0}
    error "unrecognized antenna report"
}
proc verify {tag} { set a [ant]; clearDrc; catch {checkPlace out/cp_$tag.rpt}; set cp [exec sh -c "grep -q 'No violations found' out/cp_$tag.rpt && echo 0 || echo X"]; clearDrc
  verify_drc -limit 1000 -report out/drc_$tag.rpt; set dr [llength [dbGet -e top.markers]]; clearDrc
  verifyConnectivity -type all -error 1000 -warning 1000 -report out/conn_$tag.rpt; set cn [llength [dbGet -e top.markers]]; clearDrc
  puts "E $tag VERIFY antenna $a place $cp drc $dr conn $cn"; flush stdout; return [expr {$a==0 && $cp eq "0" && $dr==0 && $cn==0}] }
proc clock_map {} {
    set result {}
    foreach bank [lsort $::dsr] {
        set term [dbGet -p top.insts.instTerms.name $bank/CLK]
        lappend result [list $bank [dbGet $term.net.name]]
    }
    return $result
}
proc assess {label} {
    set_analysis_view -setup {av_max} -hold {av_max}
    set w [r2rw]
    set e [icge]
    set s [sramin]
    set f [open out/$label.tsv w]
    puts $f "bank\trise_ns\tfall_ns\tlow_ns\thigh_ns"
    set lo 9; set hi 9; set failed 0
    foreach bank [lsort $::dsr] {
        set pin [get_pins $bank/CLK]
        set r [get_property $pin arrival_max_rise]
        set t [get_property $pin arrival_max_fall]
        set l [expr {1.560+$r-$t}]
        set h [expr {1.560-$l}]
        if {$l<0.886999} {incr failed}
        if {$l<$lo} {set lo $l; set worst $bank}
        if {$h<$hi} {set hi $h}
        puts $f "$bank\t$r\t$t\t$l\t$h"
    }
    close $f
    puts [format "DUTY %s low %.4f high %.4f failing %d worst %s r2r %+.4f icgE %+.4f sramin %+.4f" $label $lo $hi $failed $worst $w $e $s]
    flush stdout
}
