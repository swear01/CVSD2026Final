# O3 private copy of exp/a1/si/ship/edit.tcl: site picker skips sites with M1/M2 signal wires
source physical.tcl
source pincheck.tcl
source route.tcl
source qn3.tcl
set ::dsr [dbGet [dbGet -p2 top.insts.cell.name sram_1024x8_t13].name]
set clockref [clock_map]
defOut -floorplan -netlist -routing out/geometry_base.def
deleteEmptyModule
saveNetlist out/raw.v -excludeCellInst {FILL64 FILL32 FILL16 FILL8 FILL4 FILL2 FILL1 ANTENNA}
set plans [exec python3 -B plan.py]
puts "A1 PLAN $plans"
addFiller -cell {FILL64 FILL32 FILL16 FILL8 FILL4 FILL2 FILL1} -prefix FILLER
set sites {}
foreach ptr [dbGet -e -p2 top.insts.cell.name FILL*] {
    if {![regexp {^FILL(4|8|16|32|64)$} [dbGet $ptr.cell.name]]} continue
    set ori [dbGet $ptr.orient]
    if {$ori ni {R0 MX}} continue
    set box [lindex [dbGet $ptr.box] 0]
    lappend sites [list [lrange $box 0 1] $ori [dbGet $ptr.name] $box]
}
puts "A1 free sites [llength $sites]"
if {![llength $sites]} {error "no fillers found after addFiller"}
proc o3_dirty {box} {
    foreach w [dbQuery -areas [list $box] -objType wire] {
        if {[dbGet -e $w.layer.name] in {METAL1 METAL2}} {return 1}
    }
    return 0
}
proc near_site {inst} {
    global sites
    lassign [lindex [dbGet [ip $inst].box] 0] a b
    set best 1e9;set idx 0
    foreach site $sites {
        lassign [lindex $site 0] x y
        set dist [expr {abs($x-$a)+abs($y-$b)}]
        # O3 12/16: skip filler sites that already carry METAL1/METAL2 signal wires (nearest-site M1 short trap)
        if {$dist<$best && ![o3_dirty [lindex $site 3]]} {set best $dist;set bi $idx}
        incr idx
    }
    set sel [lindex $sites $bi]
    puts "A1 SITE $inst $sel distance $best"
    set sites [lreplace $sites $bi $bi]
    return $sel
}
proc o3_site_w {inst w} {
    # nearest clean filler site at least w um wide (O3)
    global sites
    lassign [lindex [dbGet [ip $inst].box] 0] a b
    set best 1e9;set idx 0;set bi -1
    foreach site $sites {
        lassign [lindex $site 3] x1 y1 x2 y2
        set dist [expr {abs($x1-$a)+abs($y1-$b)}]
        if {$dist<$best && ($x2-$x1)>=$w-1e-6 && ![o3_dirty [lindex $site 3]]} {set best $dist;set bi $idx}
        incr idx
    }
    if {$bi<0} {error "no clean site >= $w for $inst"}
    set sel [lindex $sites $bi]
    puts "O3 SITE $inst $sel distance $best"
    set sites [lreplace $sites $bi $bi]
    return $sel
}
proc o3_dffmux {ff master q} {
    # O3 12/16, MAIN A77 GO: EDFF(D,E,CK)->Q  ==  DFFX1 storing s=!next, D=MXI2X1(S0=E,B=D,A=QN), output from QN.
    set old [mp $ff]
    if {[dbGet [ip $ff].cell.name] ne $master || [lsort [dict keys $old]] ne {CK D E Q} || [dict get $old Q] ne $q} {error "dffmux precondition $ff $old"}
    set d [dict get $old D]; set en [dict get $old E]; set ck [dict get $old CK]
    set box [lindex [dbGet [ip $ff].box] 0]; set ori [dbGet [ip $ff].orient]
    set dn O3_DN_$ff; set mux O3_DMUX_$ff
    foreach p {D E CK Q} {detachTerm $ff $p}
    deleteInst $ff
    addNet $dn
    mk $ff DFFX1 [lrange $box 0 1] $ori [list D $dn CK $ck QN $q]
    lassign [o3_site_w $ff 3.22] xy sori
    mk $mux MXI2X1 $xy $sori [list S0 $en B $d A $q Y $dn]
    puts "BANKEDIT dffmux $ff $master->DFFX1 D=$dn CK=$ck QN=$q mux=$mux S0=$en B=$d A=$q Y=$dn"
    w3route [list $d $en $q $dn $ck]
}
proc fillers {} {addFiller -cell {FILL64 FILL32 FILL16 FILL8 FILL4 FILL2 FILL1} -prefix FILLER}
setNanoRouteMode -routeAllowPinAsFeedthrough false
if {$plans ne ""} {
    deleteFiller -prefix FILLER
    setEcoMode -batchMode false -LEQCheck false -honorDontTouch false -honorDontUse false -refinePlace false -updateTiming false
    foreach plan [split $plans "\n"] {
        lassign $plan action inst master q
        if {$action eq "inv"} {
            lassign [near_site $inst] xy ori
            w3inv $inst $master $q $xy $ori
        } elseif {$action eq "dffmux"} {
            o3_dffmux $inst $master $q
        } elseif {$action eq "change"} {
            change $inst $q
            w3route [dict values [mp $inst]]
        } else {error $plan}
    }
    setEcoMode -reset
    fillers
}
a1_enable after_qn
extractRC
set_analysis_view -setup {av_max} -hold {av_min av_max}
for {set round 0} {$round<3} {incr round} {
    report_timing -early -max_paths 20 -nworst 1 -path_type full_clock > out/hold$round.rpt
    set needs {}
    set paths [report_timing -early -max_paths 100 -nworst 1 -unique_pins -collection]
    foreach_in_collection p $paths {
        if {[get_property $p slack] >= 0} continue
        set target [get_object_name [get_property $p capturing_point]]
        puts "A1 HOLD $round $target [get_property $p slack]"
        if {[regexp {/(D|D0|D1)$} $target]} {lappend needs $target}
    }
    if {![llength $needs]} break
    if {[llength $needs]>30} {error "hold count requires review"}
    deleteFiller -prefix FILLER
    setEcoMode -refinePlace false -updateTiming false
    set idx 0
    foreach target [lsort -unique $needs] {
        lassign [near_site [file dirname $target]] xy ori
        set cell A1_hold_${round}_[incr idx]
        ecoAddRepeater -term $target -cell BUFX2 -name $cell -newNetName ${cell}_net -loc $xy -bufOrient $ori
        set ptr [ip $cell]
        if {[dbGet $ptr.orient] ne $ori} {dbSet $ptr.orient $ori}
        if {[dbGet $ptr.orient] ne $ori} {error "hold orientation"}
    }
    setEcoMode -reset
    fillers
    ecoRoute
    a1_enable hold_fix
    extractRC
}
if {[clock_map] ne $clockref} {error "SRAM clock map changed"}
deleteEmptyModule
a1_enable final
