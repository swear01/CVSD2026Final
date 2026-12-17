# O3 e2: apply a fixed list of zero-width items (O2 tri8690/zero_width.tsv NEW): downsize and/or same-group pin swap.
proc o3_metric {i} { expr {min([o3_pinslack $i],[o3_wthru $i],[o3_wdrv $i])} }
proc o3_apply_items {file} {
    set ::o3_items [dict create]
    set ::o3_alog [open out/o3_apply.tsv w]
    setEcoMode -batchMode false -LEQCheck false -honorDontTouch true -refinePlace false -updateTiming true
    set f [open $file]; set kept 0; set skip 0; set rej 0
    while {[gets $f line] >= 0} {
        lassign [split $line \t] i cell chg
        if {[dbGet -e [dbGet -p top.insts.name $i].name] eq ""} { incr skip; puts $::o3_alog "MISSING\t$i"; continue }
        set m [dbGet [ip $i].cell.name]
        if {$m ne $cell} { incr skip; puts $::o3_alog "MASTERCHANGED\t$i\t$cell\t$m"; continue }
        if {[o3_clocky $i]} { incr skip; continue }
        set nm ""; set sa ""; set sb ""
        regexp {(\w+)->(\w+) \+} "$chg +" -> om nm
        if {[regexp {^keep master} $chg]} {set nm ""}
        regexp {pinswap (\w+)->(\w+)} $chg -> sa sb
        set before [mp $i]
        if {$sa ne "" && (![dict exists $before $sa] || ![dict exists $before $sb])} { incr skip; continue }
        set s0 [o3_metric $i]; set pt0 [lrange [o3_box $i] 0 1]; set or0 [dbGet [ip $i].orient]
        if {$nm ne ""} { if {[catch {ecoChangeCell -inst $i -cell $nm}]} { incr skip; continue }; placeInstance $i {*}$pt0 $or0; dbSet [ip $i].pStatus placed }
        if {$sa ne ""} { o3_swap1 $i $sa $sb }
        set s1 [o3_metric $i]
        if {$s1 > $s0 + 0.0005} {
            incr kept; dict set ::o3_items $i [list $m $nm $sa $sb $s0]; puts $::o3_alog "KEEP\t$i\t$chg\t$s0\t$s1"
        } else {
            if {$sa ne ""} { o3_swap1 $i $sa $sb }
            if {$nm ne ""} { ecoChangeCell -inst $i -cell $m; placeInstance $i {*}$pt0 $or0; dbSet [ip $i].pStatus placed }
            check $i $before; incr rej; puts $::o3_alog "REJECT\t$i\t$chg\t$s0\t$s1"
        }
    }
    close $f; flush $::o3_alog
    setEcoMode -reset
    puts "O3 APPLY kept $kept rejected $rej skipped $skip"
    return [dict keys $::o3_items]
}
proc o3_apply_verify {} {
    set rev {}
    setEcoMode -batchMode false -LEQCheck false -honorDontTouch true -refinePlace false -updateTiming true
    dict for {i v} $::o3_items {
        lassign $v m nm sa sb s0
        set s2 [o3_metric $i]
        if {$s2 < $s0} {
            if {$sa ne ""} { o3_swap1 $i $sa $sb }
            if {$nm ne ""} { set pt [lrange [o3_box $i] 0 1]; set o [dbGet [ip $i].orient]; ecoChangeCell -inst $i -cell $m; placeInstance $i {*}$pt $o; dbSet [ip $i].pStatus placed }
            lappend rev $i; puts $::o3_alog "POSTREVERT\t$i\t$s0\t$s2"
        } else { puts $::o3_alog "POSTKEEP\t$i\t$s0\t$s2" }
    }
    setEcoMode -reset
    puts "O3 APPLY verify reverted [llength $rev]"
    close $::o3_alog
    return $rev
}
# --- e3: neighbour push for width-increasing items (data cells only; flops/ICG/clock cells never move)
proc o3_movable {o} {
    set m [dbGet $o.cell.name]
    if {[o3_seq $m] || [regexp {^(CTS_|FE_USK|XM_|clk_gate)} [dbGet $o.name]]} {return 0}
    if {[dbGet $o.pStatus] ne "placed"} {return 0}
    return [expr {![o3_clocky [dbGet $o.name]]}]
}
proc o3_rowinsts {y1 y2 xa xb skip} {
    set out {}
    foreach o [dbQuery -areas [list $xa [expr {$y1+0.01}] $xb [expr {$y2-0.01}]] -objType inst] {
        if {[dbGet $o.name] eq $skip} continue
        lappend out [list [lindex [dbGet $o.box] 0 0] $o]
    }
    return [lsort -real -index 0 $out]
}
proc o3_push {i} {
    # i already resized in place (overlapping). Push the right chain, else the left chain. Returns moved inst names or error.
    lassign [o3_box $i] x1 y1 x2 y2
    foreach side {right left} {
        set moves {}; set ok 1
        if {$side eq "right"} {
            set edge $x2
            foreach e [o3_rowinsts $y1 $y2 [expr {$x1+0.01}] [expr {$x2+12.0}] $i] {
                set o [lindex $e 1]; lassign [lindex [dbGet $o.box] 0] ox1 - ox2 -
                if {$ox1 >= $edge - 0.001} break
                if {![o3_movable $o] || [llength $moves] >= 6} {set ok 0; break}
                set d [expr {$edge-$ox1}]; lappend moves [list $o $ox1 $d]; set edge [expr {$ox2+$d}]
            }
        } else {
            set g 0
            foreach e [o3_rowinsts $y1 $y2 [expr {$x1+0.01}] [expr {$x2+0.5}] $i] {
                lassign [lindex [dbGet [lindex $e 1].box] 0] ox1 - - -
                if {$ox1 < $x2 - 0.001} { set g [expr {max($g,$x2-$ox1)}] }
            }
            if {$g <= 0} {set ok 0} else {
                set g [expr {ceil($g/0.46-0.001)*0.46}]
                placeInstance $i [expr {$x1-$g}] $y1 [dbGet [ip $i].orient]; dbSet [ip $i].pStatus placed
                set edge [expr {$x1-$g}]
                foreach e [lreverse [o3_rowinsts $y1 $y2 [expr {$x1-12.0}] [expr {$x1-0.01}] $i]] {
                    set o [lindex $e 1]; lassign [lindex [dbGet $o.box] 0] ox1 - ox2 -
                    if {$ox2 <= $edge + 0.001} break
                    if {![o3_movable $o] || [llength $moves] >= 6} {set ok 0; break}
                    set d [expr {$ox2-$edge}]; lappend moves [list $o $ox1 [expr {-$d}]]; set edge [expr {$ox1-$d}]
                }
                if {!$ok} { placeInstance $i $x1 $y1 [dbGet [ip $i].orient]; dbSet [ip $i].pStatus placed }
            }
        }
        if {!$ok} continue
        set names {}
        foreach mv $moves { lassign $mv o ox1 d; set n [dbGet $o.name]; placeInstance $n [expr {$ox1+$d}] $y1 [dbGet $o.orient]; dbSet $o.pStatus placed; lappend names $n; lappend ::o3_pushlog [list $n $ox1 $y1] }
        if {[o3_free $i [o3_box $i]]} { set ok2 1; foreach n $names { if {![o3_free $n [o3_box $n]]} {set ok2 0} } ; if {$ok2} {return $names} }
        # undo
        if {$side eq "left"} { placeInstance $i $x1 $y1 [dbGet [ip $i].orient]; dbSet [ip $i].pStatus placed }
        foreach mv $moves { lassign $mv o ox1 d; placeInstance [dbGet $o.name] $ox1 $y1 [dbGet $o.orient]; dbSet $o.pStatus placed }
    }
    error "nopush"
}
proc o3_apply_wide {file maxn} {
    set ::o3_items [dict create]; set ::o3_pushed {}
    set ::o3_alog [open out/o3_apply.tsv w]
    setEcoMode -batchMode false -LEQCheck false -honorDontTouch true -refinePlace false -updateTiming true
    set f [open $file]; set kept 0; set skip 0; set rej 0; set nopush 0; set n 0
    while {[gets $f line] >= 0 && $n < $maxn} {
        lassign [split $line \t] i cell chg
        if {[dbGet -e [dbGet -p top.insts.name $i].name] eq ""} { incr skip; continue }
        set m [dbGet [ip $i].cell.name]
        if {$m ne $cell || [o3_clocky $i]} { incr skip; puts $::o3_alog "SKIP\t$i\t$cell\t$m"; continue }
        set nm ""; set sa ""; set sb ""
        regexp {^(\w+)->(\w+)} $chg -> om nm
        regexp {pinswap (\w+)->(\w+)} $chg -> sa sb
        if {$nm eq ""} { incr skip; continue }
        incr n
        set before [mp $i]
        if {$sa ne "" && (![dict exists $before $sa] || ![dict exists $before $sb])} { incr skip; continue }
        set s0 [o3_metric $i]; set pt0 [lrange [o3_box $i] 0 1]; set or0 [dbGet [ip $i].orient]
        if {[catch {ecoChangeCell -inst $i -cell $nm}]} { incr skip; continue }
        placeInstance $i {*}$pt0 $or0; dbSet [ip $i].pStatus placed
        set moved {}
        if {![o3_free $i [o3_box $i]]} {
            if {[catch {o3_push $i} moved]} { ecoChangeCell -inst $i -cell $m; placeInstance $i {*}$pt0 $or0; dbSet [ip $i].pStatus placed; check $i $before; incr nopush; puts $::o3_alog "NOPUSH\t$i\t$chg"; continue }
        }
        if {$sa ne ""} { o3_swap1 $i $sa $sb }
        set s1 [o3_metric $i]
        if {$s1 > $s0 + 0.002} {
            incr kept; dict set ::o3_items $i [list $m $nm $sa $sb $s0]; lappend ::o3_pushed {*}$moved
            puts $::o3_alog "KEEP\t$i\t$chg\t$s0\t$s1\tpushed=[llength $moved]"
        } else {
            if {$sa ne ""} { o3_swap1 $i $sa $sb }
            ecoChangeCell -inst $i -cell $m; placeInstance $i {*}$pt0 $or0; dbSet [ip $i].pStatus placed
            foreach mv $moved { foreach e $::o3_pushlog { if {[lindex $e 0] eq $mv} { placeInstance $mv [lindex $e 1] [lindex $e 2] [dbGet [ip $mv].orient]; dbSet [ip $mv].pStatus placed } } }
            check $i $before; incr rej; puts $::o3_alog "REJECT\t$i\t$chg\t$s0\t$s1"
        }
    }
    close $f; flush $::o3_alog
    setEcoMode -reset
    puts "O3 WIDE tried $n kept $kept rejected $rej nopush $nopush skipped $skip pushed_cells [llength [lsort -unique $::o3_pushed]]"
    return [dict keys $::o3_items]
}
