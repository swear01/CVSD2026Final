proc w3route {list_nets} {
 deselectAll
 foreach n [lsort -unique $list_nets] {selectNet $n}
 setNanoRouteMode -routeSelectedNetOnly true -routeWithEco true -routeInsertAntennaDiode false
 ecoRoute
 setNanoRouteMode -routeSelectedNetOnly false
 deselectAll
}
proc w3complement {ff master live qn} {
 set original [mp $ff]
 if {[dbGet [ip $ff].cell.name] ne $master || [dict exists $original QN] || [dict get $original Q] ne $live} {error "master $ff"}
 addNet $qn
 attachTerm $ff QN $qn
 check $ff [dict replace $original QN $qn]
}
proc w3xor_mux {ff master live load cell pos ori} {
 set old [mp $load];set gate [dbGet [ip $load].cell.name]
 if {![regexp {^X(N)?OR2X(1|2|4|L)$} $gate] || ![regexp {^MXI2X(1|2|4)$} $cell]} {error "unsupported conversion"}
 if {[dict get $old A] eq $live} {set s [dict get $old B]} elseif {[dict get $old B] eq $live} {set s [dict get $old A]} else {error "incorrect load"}
 set y [dict get $old Y];set qn W3_BQN_$ff
 w3complement $ff $master $live $qn
 foreach p {A B Y} {detachTerm $load $p};deleteInst $load
 if {[string match XNOR* $gate]} {set a $live;set b $qn} else {set a $qn;set b $live}
 mk W3_BMUX_$ff $cell $pos $ori [list A $a B $b S0 $s Y $y]
 puts "BANKEDIT mux $ff $master $live $load $gate $cell $s $y"
 w3route [list $live $s $qn $y]
}
proc w3inv {ff master live pos ori} {
 set qn W3_BQN_$ff
 set sibling 0
 foreach ptr [dbGet -p2 top.insts.cell.name $master] {
  set i [dbGet $ptr.name]
  if {$i eq $ff} continue
  if {[dict exists [mp $i] Q] && [llength [signature [dict get [mp $i] Q]]]>1} {incr sibling}
 }
 if {!$sibling} {error "would lose all Q pins of $master"}
 set original [mp $ff]
 w3complement $ff $master $live $qn
 detachTerm $ff Q
 mk W3_BINV_$ff INVX2 $pos $ori [list A $qn Y $live]
 check $ff [dict replace [dict remove $original Q] QN $qn]
 puts "BANKEDIT inv $ff $master $live"
 w3route [list $live $qn]
}
proc w3port {driver original new} {
 set before [mp $driver]
 if {[dbGet [ip $driver].cell.name] ne $original || ![regexp {^o_out_(valid|data\[[0-9]+\])$} [dict get $before Y]] || [llength [signature [dict get $before Y]]]!=1} {error "unexpected port"}
 if {![regexp {^INVX[0-9]+$} $original] || ![regexp {^INVX[0-9]+$} $new]} {error "unexpected maindriver"}
 change $driver $new
 puts "BANKEDIT port $driver $original $new [dict get $before A] [dict get $before Y]"
 w3route [list [dict get $before A] [dict get $before Y]]
}
