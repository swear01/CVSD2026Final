proc ip {i} {
    set p [dbGet -p top.insts.name $i]
    if {$p eq "0x0"} {error "missing instance $i"}
    return $p
}
proc mp {i} {
    set data {}
    foreach it [dbGet [ip $i].instTerms] {
        set net [lindex [dbGet -e $it.net.name] 0]
        if {$net ne ""} {dict set data [file tail [lindex [dbGet $it.name] 0]] $net}
    }
    return $data
}
proc check {i expected} {
    set got [mp $i]
    if {[lsort [dict keys $got]] ne [lsort [dict keys $expected]]} {error "$i pinset expected $expected got $got"}
    dict for {p n} $expected {if {[dict get $got $p] ne $n} {error "$i/$p net expected $n got [dict get $got $p]"}}
    puts "C1540 PINCHECK $i [dict size $expected] OK"
}
proc change {i m} {
    set before [mp $i]
    ecoChangeCell -inst $i -cell $m
    if {[dbGet [ip $i].cell.name] ne $m} {error "$i master mismatch"}
    check $i $before
}
proc mk {n m pt o pins} {
    addInst -cell $m -inst $n
    placeInstance $n {*}$pt $o
    dbSet [ip $n].pStatus placed
    dict for {pin net} $pins {attachTerm $n $pin $net}
    check $n $pins
}
