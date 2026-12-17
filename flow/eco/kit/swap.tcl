# O3 e8690 A77 commutative pin swaps on failing paths (logic-preserving: symmetric inputs of NAND/NOR/AND/OR/XOR/XNOR only).
proc o3_symm {m} { regexp {^(NAND[234]|NOR[234]|AND[234]|OR[234]|XOR2|XNOR2|CLKAND2|CLKXOR2)(XL|X\d+)$} $m }
proc o3_pinslack {i} {
    # worst slack over paths through any input pin of i
    set w 9
    foreach it [dbGet [ip $i].instTerms] {
        if {[dbGet $it.isOutput]} continue
        set p [report_timing -late -through [get_pins [lindex [dbGet $it.name] 0]] -max_paths 1 -collection]
        if {[sizeof_collection $p]} { set s [get_property $p slack]; if {$s < $w} {set w $s} }
    }
    return $w
}
proc o3_swap1 {i a b} {
    set na [lindex [dbGet [dbGet -p [ip $i].instTerms.name $i/$a].net.name] 0]
    set nb [lindex [dbGet [dbGet -p [ip $i].instTerms.name $i/$b].net.name] 0]
    detachTerm $i $a; detachTerm $i $b
    attachTerm $i $a $nb; attachTerm $i $b $na
    return [list $na $nb]
}
proc o3_swaps {thr maxn} {
    if {![info exists ::o3_s0]} {set ::o3_s0 [dict create]}
    set ::o3_slog [open out/o3_swap.tsv a]
    setEcoMode -batchMode false -LEQCheck false -honorDontTouch true -refinePlace false -updateTiming true
    set paths [report_timing -late -from [all_registers] -to [all_registers] -max_paths 400 -nworst 1 -unique_pins -max_slack $thr -collection]
    set cands {}; set seen {}
    foreach_in_collection p $paths {
        foreach_in_collection pt [get_property $p timing_points] {
            set pin [get_object_name [get_property $pt pin]]
            set i [file dirname $pin]; set pn [file tail $pin]
            if {$i eq "." || $pn eq "Y" || $pn eq "A" || [dict exists $seen $i]} continue
            set m [dbGet -e [dbGet -p top.insts.name $i].cell.name]
            if {$m eq "" || ![o3_symm $m]} continue
            if {[regexp {^(CTS_|FE_USK|clk_gate)} $i] || [o3_clocky $i]} continue
            dict set seen $i 1; lappend cands [list $i $pn $m]
        }
    }
    puts "O3 SWAP candidates [llength $cands]"
    set kept 0; set tried 0; set touched {}
    foreach c $cands {
        lassign $c i pn m
        incr tried; if {$tried > $maxn} break
        set before [mp $i]; set s0 [o3_pinslack $i]
        o3_swap1 $i $pn A
        set s1 [o3_pinslack $i]
        if {$s1 > $s0 + 0.0005} { incr kept; lappend touched $i; dict set ::o3_s0 $i [list $pn $s0]; puts $::o3_slog "$i\t$m\t$pn<->A\t$s0\t$s1" } else { o3_swap1 $i $pn A; check $i $before }
    }
    close $::o3_slog
    setEcoMode -reset
    puts "O3 SWAP tried $tried kept $kept"
    return $touched
}
proc o3_swap_verify {} {
    # post-route: revert swaps whose routed input-side worst slack is worse than the pre-swap value
    set rev {}
    dict for {i v} $::o3_s0 {
        lassign $v pn s0
        set s2 [o3_pinslack $i]
        if {$s2 < $s0} { set before [mp $i]; o3_swap1 $i $pn A; lappend rev $i; puts $::o3_vlog "REVERT\t$i\t$s0\t$s2" } else { puts $::o3_vlog "KEEP\t$i\t$s0\t$s2" }
    }
    puts "O3 SWAP verify kept [expr {[dict size $::o3_s0]-[llength $rev]}] reverted [llength $rev]"
    return $rev
}
