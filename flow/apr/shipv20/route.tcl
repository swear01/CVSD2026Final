proc signature {name} {
    set net [dbGet -p top.nets.name $name]
    if {$net eq "0x0"} {error "missing net $name"}
    return [lsort [dbGet $net.instTerms.name]]
}
proc wires {name} {
    set net [dbGet -p top.nets.name $name]
    puts "QWIRE $name [dbGet $net.wires.layer.name] [dbGet $net.wires.length]"
}
proc reroute_data {nets bottom top {ndr {}}} {
    set signatures {}
    deselectAll
    foreach n $nets {
        dict set signatures $n [signature $n]
        wires $n
        setAttribute -net $n -bottom_preferred_routing_layer $bottom -top_preferred_routing_layer $top -preferred_routing_layer_effort high
        if {$ndr ne {}} {setAttribute -net $n -non_default_rule $ndr}
        editDelete -net $n -type regular
        set ptr [dbGet -p top.nets.name $n]
        if {[llength [dbGet -e $ptr.wires]]} {error "regular routing still on $n"}
        selectNet $n
    }
    setNanoRouteMode -routeSelectedNetOnly true -routeWithEco true -drouteFixAntenna true
    routeDesign
    setNanoRouteMode -routeSelectedNetOnly false
    deselectAll
    dict for {n before} $signatures {
        set after [signature $n]
        foreach term $before {
            if {$term ni $after} {error "$n lost $term"}
        }
        foreach term $after {
            if {$term ni $before} {
                set name [file dirname $term]
                if {[dbGet [ip $name].cell.name] ne "ANTENNA"} {error "$n gained active pin $term"}
                puts "Q1540 DIODE $n $term"
            }
        }
        puts "Q1540 PINSET $n OK"
        wires $n
    }
}
