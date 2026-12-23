# bandshift.tcl: METAL2 shorts / spacing faults between cells and the band straps in a ROUTED layout that was placed with the old (not grid-snapped) strap blockages.
# after bandhold_off and bandstrap_off, before addFiller:  source bandshift.tcl; bandshift        (bandshift 1 = move every cell in the zone, not only those with a DRC fault)
# Steps, each only for faults that are left: 1 reroute the nets named in the faults (no clock net); 2 mirror the cell in place; 3 push.
# A cell beside a fault moves sideways in its own row, by whole sites, out of the strap zone; row neighbours are pushed along into the next gaps (at most 40 cells per fault, 9.66 um per cell, no clock cell other than flops, no cell of a clock pair); then ecoRoute. Needs out/band_straps.txt.
proc bs_straps {} { set S {}; set f [open out/band_straps.txt]; foreach l [split [read $f] \n] { if {$l eq "" || [string match #* $l]} continue; lassign $l n x a b m; lappend S [list [expr {floor(($x-0.5)/0.46+1e-6)*0.46}] $a [expr {ceil(($x+0.5)/0.46-1e-6)*0.46}] $b $x] }; close $f; return $S }
proc bs_marks {} { clearDrc; verify_drc -limit 20000 -report out/bandshift_drc.rpt; set r {}; foreach k [dbGet -e top.markers] { lassign [lindex [dbGet $k.box] 0] a b c d; foreach s $::BS { lassign $s p q u v x; if {$c > $x-1.0 && $a < $x+1.0 && $d > $q && $b < $v} {lappend r [list $a $b $c $d]; break} } }; set ::BSN [llength [dbGet -e top.markers]]; clearDrc; return $r }

# push p in direction sg; returns list {cell newx} or {} if not possible
proc bs_push {p sg} { set W [lindex [lindex [dbGet top.fPlan.box] 0] 2]; lassign [lindex [dbGet $p.box] 0] x0 y0 x1 y1; set Z {}; foreach s $::BS { lassign $s a b c d x; if {$y1 > $b+0.35 && $y0 < $d-0.35} {lappend Z [list $a $c]} }
  set R {}; foreach q [dbQuery -area [list [expr {$x0-60}] [expr {$y0+0.1}] [expr {$x1+60}] [expr {$y1-0.1}]] -objType inst] { set c [dbGet $q.cell.name]; if {[string match sram* $c] || $q eq $p} continue; lassign [lindex [dbGet $q.box] 0] a b c2 d; if {$sg > 0 ? $a >= $x1-0.01 : $c2 <= $x0+0.01} {lappend R [list $q $a $c2]} }
  set R [lsort -real -index 1 $R]; if {$sg < 0} {set R [lreverse $R]}
  set out {}; set lim [expr {$sg > 0 ? $x0 : $x1}]; # the front: next free x in direction sg
  foreach r [concat [list [list $p $x0 $x1]] $R] { lassign $r q a b; set w [expr {$b-$a}]; set first [expr {$q eq $p}]
    if {$sg > 0} {set na [expr {max($a,$lim)}]} else {set na [expr {min($a,$lim-$w)}]}
    if {!$first && abs($na-$a) < 0.01} {return $out}
    set go 1; while {$go} {set go 0; foreach z $Z { lassign $z u v; if {$na+$w > $u+0.01 && $na < $v-0.01} {set na [expr {$sg > 0 ? $v : $u-$w}]; set go 1} }}
    if {$na < 0 || $na+$w > $W || abs($na-$a) > 9.67 || [llength $out] >= 40} {return {}}
    set nm [lindex [dbGet $q.name] 0]; set c [dbGet $q.cell.name]; if {[regexp {^(CLK|TLAT)} $c] || [string match *V7_PAIR* $nm]} {return {}}
    lappend out [list $q $na]; set lim [expr {$sg > 0 ? $na+$w : $na}] }
  return $out }

proc bs_cells {mk} { set L {}; foreach s $::BS { lassign $s a b c d x; foreach p [dbQuery -area [list [expr {$a+0.01}] [expr {$b+0.05}] [expr {$c-0.01}] [expr {$d-0.05}]] -objType inst] { if {[string match sram* [dbGet $p.cell.name]] || [string match FILL* [dbGet $p.cell.name]]} continue
    lassign [lindex [dbGet $p.box] 0] x0 y0 x1 y1; foreach m $mk { lassign $m a2 b2 c2 d2; if {$a2 < $x1+0.6 && $c2 > $x0-0.6 && $b2 < $y1+0.3 && $d2 > $y0-0.3} {lappend L $p; break} } } }; return [lsort -unique $L] }
proc bs_nets {} { set f [open out/bandshift_drc.rpt]; set N {}; foreach l [split [read $f] \n] { if {![string match *METAL2* $l] || ![string match "*Special Wire of Net V*" $l]} continue; foreach {- n} [regexp -all -inline {Regular (?:Wire|Via) of Net (\S+)} $l] { set o [dbGet -p top.nets.name $n]; if {$o eq "0x0" || [dbGet $o.isClock]} continue; lappend N $n } }; close $f; return [lsort -unique $N] }
proc bs_place {q x o} { set st [dbGet $q.pStatus]; if {$st eq "fixed"} {dbSet $q.pStatus placed}; placeInstance [lindex [dbGet $q.name] 0] $x [lindex [lindex [dbGet $q.box] 0] 1] $o -placed }
proc bandshift {} { set ::BS [bs_straps]; set mk [bs_marks]; puts "V7 BANDSHIFT before: DRC $::BSN, at straps [llength $mk]"
  if {[llength $mk]} { set N [bs_nets]; puts "V7 BANDSHIFT step 1 reroute nets: $N"; foreach n $N {editDelete -nets $n -type Signal}; ecoRoute; set mk [bs_marks]; puts "V7 BANDSHIFT step 1: DRC $::BSN, at straps [llength $mk]" }
  if {[llength $mk]} { set mv {}; foreach p [bs_cells $mk] { set nm [lindex [dbGet $p.name] 0]; if {[regexp {^(CLK|TLAT)} [dbGet $p.cell.name]] || [string match *V7_PAIR* $nm]} continue; bs_place $p [lindex [lindex [dbGet $p.box] 0] 0] [dict get {R0 MY MY R0 MX R180 R180 MX} [dbGet $p.orient]]; lappend mv $nm }
    puts "V7 BANDSHIFT step 2 mirrored: $mv"; ecoRoute; set mk [bs_marks]; puts "V7 BANDSHIFT step 2: DRC $::BSN, at straps [llength $mk]" }
  if {[llength $mk]} { set mv {}; set bad {}; foreach p [bs_cells $mk] { set best {}; foreach sg {1 -1} { set r [bs_push $p $sg]; if {[llength $r] && (![llength $best] || [llength $r] < [llength $best])} {set best $r} }; if {![llength $best]} {lappend bad [lindex [dbGet $p.name] 0]; continue}
      foreach e $best { lassign $e q n; lappend mv "[lindex [dbGet $q.name] 0] [format %+.2f [expr {$n-[lindex [lindex [dbGet $q.box] 0] 0]}]]"; bs_place $q $n [dbGet $q.orient] } }
    puts "V7 BANDSHIFT step 3 pushed [llength $mv]: $mv; no room: $bad"; if {[llength $mv]} {ecoRoute}; set mk [bs_marks]; puts "V7 BANDSHIFT step 3: DRC $::BSN, at straps [llength $mk]" }
  puts "V7 BANDSHIFT [expr {[llength $mk] ? "FAIL" : "PASS"}] at straps [llength $mk], DRC in total $::BSN"; flush stdout }
