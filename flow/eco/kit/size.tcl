# O3 e8690 greedy data-side sizing at the 1.600 guide clock (SI on + A76). Clock/sinks/SRAM fixed.
source /home/user/.agent-worktrees/cvsd-final-sce-main/exp/o2/w160/sion/lib.tcl
proc o3_seq {m} { regexp {^(S?E?DFF|MDFF|TLAT|sram|FILL|ANTENNA|TIE)} $m }
proc o3_family {m} {
    if {![regexp {^(.*?)(XL|X\d+)$} $m -> b s]} {return {}}
    set out {}
    foreach c [dbGet head.libCells.name] { if {[regexp "^[string map {+ \\+} $b](XL|X\\d+)\$" $c -> s2]} { lappend out [list [expr {$s2 eq "XL" ? 0.5 : [string range $s2 1 end]}] $c] } }
    return [lsort -real -index 0 $out]
}
proc o3_next {m} {
    set fam [o3_family $m]; set cur [expr {[regexp {XL$} $m] ? 0.5 : [string range [lindex [regexp -inline {X\d+$} $m] 0] 1 end]}]
    foreach e $fam { if {[lindex $e 0] > $cur} {return [lindex $e 1]} }
    return ""
}
proc o3_clocky {i} {
    foreach it [dbGet [ip $i].instTerms] { set n [lindex [dbGet -e $it.net] 0]; if {$n ne "" && $n ne "0x0" && [dbGet $n.isClock]} {return 1} }
    return 0
}
proc o3_wthru {i} {
    set p [report_timing -late -through [get_pins $i/*] -max_paths 1 -collection]
    if {[sizeof_collection $p]} {return [get_property $p slack]} {return 9}
}
proc o3_wdrv {i} {
    # worst slack over paths through every driver of i's input nets (captures input-cap penalty on side branches)
    set w 9
    foreach it [dbGet [ip $i].instTerms] {
        if {[dbGet $it.isOutput]} continue
        set n [lindex [dbGet -e $it.net.name] 0]; if {$n eq ""} continue
        set p [report_timing -late -through [get_nets $n] -max_paths 1 -collection]
        if {[sizeof_collection $p]} { set s [get_property $p slack]; if {$s < $w} {set w $s} }
    }
    return $w
}
proc o3_box {i} { lindex [dbGet [ip $i].box] 0 }
proc o3_free {i box} {
    # true if no other placed instance (fillers already deleted) overlaps box (shrunk by 1 nm)
    lassign $box x1 y1 x2 y2
    foreach o [dbQuery -areas [list [expr {$x1+0.001}] [expr {$y1+0.001}] [expr {$x2-0.001}] [expr {$y2-0.001}]] -objType inst] {
        if {[dbGet $o.name] ne $i} {return 0}
    }
    return 1
}
proc o3_fit {i} {
    # after a master change with refinePlace off: keep in place if free, else try shifting left by the growth, else fail
    set b [o3_box $i]
    if {[o3_free $i $b]} {return 1}
    lassign $b x1 y1 x2 y2
    set w [expr {$x2-$x1}]
    foreach dx {0.46 -0.46 0.92 -0.92 1.38 -1.38 1.84 -1.84 2.30 -2.30 2.76 -2.76} {
        set nb [list [expr {$x1-$dx}] $y1 [expr {$x2-$dx}] $y2]
        if {[o3_free $i $nb]} { placeInstance $i [expr {$x1-$dx}] $y1 [dbGet [ip $i].orient]; dbSet [ip $i].pStatus placed; return 1 }
    }
    return 0
}
proc o3_size {passes thr} {
    set ::o3_log [open out/o3_size.tsv a]
    set ::o3_fixed {}
    foreach i [dbGet top.insts.name] {
        set m [dbGet [ip $i].cell.name]
        if {([o3_seq $m] || [regexp {^(CTS_|FE_USK|XM_)} $i] || [o3_clocky $i]) && [dbGet [ip $i].pStatus] eq "placed"} { dbSet [ip $i].pStatus fixed; lappend ::o3_fixed $i }
    }
    puts "O3 SIZE fixed [llength $::o3_fixed]"
    setEcoMode -batchMode false -LEQCheck true -honorDontTouch true -honorDontUse false -refinePlace false -updateTiming true
    set ::o3_changed {}
    for {set pass 1} {$pass <= $passes} {incr pass} {
        lassign [r2rs] w n t
        puts "O3 SIZE pass $pass start r2r $w n $n tns $t"
        set paths [report_timing -late -from [all_registers] -to [all_registers] -max_paths 400 -nworst 1 -unique_pins -max_slack $thr -collection]
        set score [dict create]
        foreach_in_collection p $paths {
            set s [get_property $p slack]
            foreach_in_collection pt [get_property $p timing_points] {
                set pin [get_object_name [get_property $pt pin]]
                set i [file dirname $pin]; if {$i eq "."} continue
                if {[dbGet -e [dbGet -p top.insts.name $i].cell.name] eq ""} continue
                dict incr score $i [expr {int(1000*($thr-$s))+1}]
            }
        }
        set cand [lsort -stride 2 -index 1 -integer -decreasing $score]
        set kept 0; set tried 0; set ::o3_nofit 0
        foreach {i sc} $cand {
            set m [dbGet [ip $i].cell.name]
            if {[o3_seq $m] || [regexp {^(CTS_|FE_USK|XM_|clk_gate)} $i] || [o3_clocky $i]} continue
            set nx [o3_next $m]; if {$nx eq ""} continue
            if {$tried >= 120} break
            incr tried
            set a0 [o3_wthru $i]; set d0 [o3_wdrv $i]
            set before [mp $i]
            if {[catch {ecoChangeCell -inst $i -cell $nx} err]} { puts "O3 SIZE skip $i $err"; continue }
            if {[dbGet [ip $i].cell.name] ne $nx} { continue }
            set pt0 [lrange [o3_box $i] 0 1]
            if {![o3_fit $i]} { incr ::o3_nofit; ecoChangeCell -inst $i -cell $m; placeInstance $i {*}$pt0 [dbGet [ip $i].orient]; dbSet [ip $i].pStatus placed; check $i $before; continue }
            check $i $before
            set a1 [o3_wthru $i]; set d1 [o3_wdrv $i]
            if {$a1 > $a0 + 0.0005 && $d1 >= min($d0,$a0) - 0.0002} {
                incr kept; lappend ::o3_changed $i; puts $::o3_log "$pass\t$i\t$m\t$nx\t$a0\t$a1\t$d0\t$d1"
            } else {
                ecoChangeCell -inst $i -cell $m; placeInstance $i {*}$pt0 [dbGet [ip $i].orient]; dbSet [ip $i].pStatus placed; check $i $before
            }
        }
        lassign [r2rs] w n t
        puts "O3 SIZE pass $pass end tried $tried nofit $::o3_nofit kept $kept r2r $w n $n tns $t"
        flush $::o3_log
        if {$kept == 0} break
    }
    close $::o3_log
    setEcoMode -reset
}
proc o3_unfix {} { foreach i $::o3_fixed { dbSet [ip $i].pStatus placed } }
proc o3_route_changed {insts {sinkok {}}} {
    set nets {}
    foreach i [lsort -unique $insts] { dict for {pin n} [mp $i] {
        if {[dbGet [dbGet -p top.nets.name $n].isClock]} { if {$i in $sinkok && $pin eq "CK"} continue; error "clock net on changed $i $n" }
        lappend nets $n } }
    puts "O3 ROUTE nets [llength [lsort -unique $nets]] insts [llength [lsort -unique $insts]]"
    w3route $nets
}
