# V7 QN fix (SCE330 ECO4 / B QN-LVS precedent): ICV blackbox LVS needs every latch/flop master in the netlist that has a
# QN pin to use QN on >= 1 instance. For each such master with no QN user, rewire the most-slack instance Q-net via QN -> INVX1.
# env QNM: master list or "auto" (default: every master present whose lib cell has a QN pin). Fixed insts + INVs -> dontTouch
# so later opt cannot resize them away (seen on ecoH 1.81: TLATX4 resized, EDFFTRX1/TLATNX4 created by opt).
proc qnmasters {} {
  set r {}
  foreach m [lsort -unique [dbGet top.insts.cell.name]] {
    if {[lsearch -exact [dbGet [dbGet -p head.libCells.name $m].terms.name] QN] >= 0} {lappend r $m}
  }
  return $r
}
proc pinused {m pin} {
  foreach p [dbGet -e -p2 top.insts.cell.name $m] {
    set t [dbGet -e -p $p.instTerms.name [dbGet $p.name]/$pin]
    if {$t ne "" && [dbGet $t.net] ne "0x0"} {return 1}
  }
  return 0
}
# blackbox LVS needs every port used on >= 1 instance of the master: QN and (if the master has it) Q
proc qnunused {} {
  set r {}
  foreach m [qnmasters] {
    set hasq [expr {[lsearch -exact [dbGet [dbGet -p head.libCells.name $m].terms.name] Q] >= 0}]
    if {![pinused $m QN] || ($hasq && ![pinused $m Q])} {lappend r $m}
  }
  return $r
}
# masters with a single Q-using instance cannot use both Q and QN: move every instance to a present sibling size
# (same base name) so that the merged master uses both Q and QN (fl3e z5252: 1 Q-only EDFFX1 -> EDFFXL whose 16 insts use QN only); undo an earlier QN->INV rewire on those instances first.
proc qnswap {m} {
  if {![regexp {^(.+?)(XL|X\d+)$} $m -> base s]} {return 0}
  set sib ""
  foreach c [qnmasters] {
    # sibling acceptable if the merged master (sibling + moved instances) uses both Q and QN
    if {$c ne $m && [regexp "^${base}(XL|X\\d+)\$" $c] && ([pinused $c Q] || [pinused $m Q]) && ([pinused $c QN] || [pinused $m QN])} {
      set dc [expr {abs([lsearch {XL X1 X2 X3 X4 X6 X8} [string range $c [string length $base] end]] - [lsearch {XL X1 X2 X3 X4 X6 X8} $s])}]
      if {$sib eq "" || $dc < $bd || ($dc == $bd && [lsearch {XL X1 X2 X3 X4 X6 X8} [string range $c [string length $base] end]] > [lsearch {XL X1 X2 X3 X4 X6 X8} $s])} {set sib $c; set bd $dc}
    }
  }
  if {$sib eq ""} {puts "V7 QNSWAP $m no fully-used sibling"; return 0}
  foreach p [dbGet -e -p2 top.insts.cell.name $m] {
    set i [dbGet $p.name]
    set qnt [dbGet -e -p $p.instTerms.name $i/QN]
    if {$qnt ne "" && [dbGet $qnt.net] ne "0x0"} {
      set qn [dbGet $qnt.net.name]
      set invs [dbGet -e [dbGet -p [dbGet -p top.nets.name $qn].instTerms.isInput 1].inst.name]
      if {[llength $invs] == 1 && [string match sce334_qninv_* [lindex $invs 0]]} {
        set inv [lindex $invs 0]
        set out [dbGet [dbGet -p [dbGet -p top.insts.name $inv].instTerms.name $inv/Y].net.name]
        dbSet [dbGet -p top.insts.name $inv].dontTouch false
        detachTerm $inv A; detachTerm $inv Y; deleteInst $inv
        detachTerm $i QN; attachTerm $i Q $out; catch {deleteNet $qn}
        puts "V7 QNSWAP undo QN on $i (inv $inv, net $out)"
      } else { puts "V7 QNSWAP $i QN drives [llength $invs] loads, left as is" }
    }
    dbSet $p.dontTouch false
    ecoChangeCell -inst $i -cell $sib
    puts "V7 QNSWAP $i $m -> $sib"
  }
  return 1
}
set QNM [envd QNM auto]; if {$QNM eq "auto"} {set QNM [qnunused]}
puts "V7 QN masters to fix: $QNM"
stage qnfix
catch {deleteFiller -prefix FILLER}
set k [llength [dbGet -e top.insts.name sce334_qninv_*]]; set invs {}
set QNM2 {}
# QNPULL "from:to ...": move ONE QN-using instance (most QN slack) of master `from` to the LEQ sibling `to`, so a
# single-instance Q-only `to` also gets a QN user (fl3e z5252: EDFFXL:EDFFX1; merging all XL<->X1 broke timing,
# and a non-LEQ re-create of the clock sink dropped the clock / could not legalize)
set qmoved 0
foreach pr [envd QNPULL {}] {
  lassign [split $pr :] fm tc
  set best ""; set bs -1e9
  foreach p [dbGet -e -p2 top.insts.cell.name $fm] {
    set i [dbGet $p.name]; set qnt [dbGet -e -p $p.instTerms.name $i/QN]
    if {$qnt eq "" || [dbGet $qnt.net] eq "0x0"} continue
    # score = min(QN launch slack, capture slack at D/E): the target size can have a much larger setup (XL->X1: ~0.2 ns)
    set sl [get_property [report_timing -late -through [get_pins $i/QN] -collection -max_paths 1] slack]
    set sc [get_property [report_timing -late -to [get_pins [list $i/D $i/E]] -collection -max_paths 1] slack]
    if {$sl eq "" || $sc eq ""} continue
    set sl [expr {min($sl, $sc)}]; puts "V7 QNPULL cand $i qn/capture score $sl"
    if {$sl > $bs} {set bs $sl; set best $i}
  }
  if {$best eq ""} {puts "V7 QNPULL $fm: no QN-using instance"; continue}
  dbSet [dbGet -p top.insts.name $best].dontTouch false
  ecoChangeCell -inst $best -cell $tc; dbSet [dbGet -p top.insts.name $best].dontTouch true
  puts "V7 QNPULL $best $fm -> $tc (QN slack $bs)"; incr qmoved
}
# QN used but Q unused on every instance: rewire the most-slack instance's QN load as Q -> INVX1 (mirror of the QN rewire below)
set rinvs {}
foreach master $QNM {
  if {$master ni [qnunused] || ![pinused $master QN] || [pinused $master Q]} continue
  set best ""; set bs -1e9
  foreach p [dbGet -e -p2 top.insts.cell.name $master] {
    set i [dbGet $p.name]; set qnt [dbGet -e -p $p.instTerms.name $i/QN]
    if {$qnt eq "" || [dbGet $qnt.net] eq "0x0"} continue
    set s [get_property [report_timing -late -through [get_pins $i/QN] -collection -max_paths 1] slack]
    set h [get_property [report_timing -early -through [get_pins $i/QN] -collection -max_paths 1] slack]
    if {$s eq "" || $h eq ""} continue
    set m [expr {min($s, 4*$h)}]; if {$m > $bs} {set bs $m; set best $i; set bsetup $s; set bhold $h}
  }
  if {$best eq ""} continue
  set p [dbGet -p top.insts.name $best]; set net [lindex [dbGet [dbGet -p $p.instTerms.name $best/QN].net.name] 0]
  set k2 0; while {[dbGet -e top.insts.name sce334_qrinv_$k2] ne ""} {incr k2}
  set q sce334_qr_$k2; set inv sce334_qrinv_$k2
  addNet $q; detachTerm $best QN; attachTerm $best Q $q
  addInst -cell INVX1 -inst $inv -loc [lindex [dbGet $p.pt] 0]; attachTerm $inv A $q; attachTerm $inv Y $net
  dbSet [dbGet -p top.insts.name $inv].dontTouch true; dbSet $p.dontTouch true; lappend rinvs $inv
  puts "V7 QNR $master $best setup $bsetup hold $bhold net $net (QN -> Q+INV)"
}
foreach master $QNM {
  if {$master ni [qnunused]} {puts "V7 QN $master already fixed"; continue}
  set nq 0; foreach p [dbGet -e -p2 top.insts.cell.name $master] { set t [dbGet -e -p $p.instTerms.name [dbGet $p.name]/Q]; if {$t ne "" && [dbGet $t.net] ne "0x0"} {incr nq} }
  if {$nq < 2 || [pinused $master QN]} { qnswap $master } else { lappend QNM2 $master }
}
foreach master $QNM2 {
  set best ""; set bs -1e9; set used 0
  foreach p [dbGet -e -p2 top.insts.cell.name $master] {
    set i [dbGet $p.name]
    set qt [dbGet -e -p $p.instTerms.name $i/Q]; set qnt [dbGet -e -p $p.instTerms.name $i/QN]
    if {$qnt ne "" && [dbGet $qnt.net] ne "0x0"} {set used 1; break}
    if {$qt eq "" || [dbGet $qt.net] eq "0x0"} continue
    set s [get_property [report_timing -late -through [get_pins $i/Q] -collection -max_paths 1] slack]
    set h [get_property [report_timing -early -through [get_pins $i/Q] -collection -max_paths 1] slack]
    if {$s eq "" || $h eq ""} continue
    set m [expr {min($s, 4*$h)}]
    if {$m > $bs} {set bs $m; set best $i; set bsetup $s; set bhold $h}
  }
  if {$used || $best eq ""} {puts "V7 QN $master skipped used=$used present=[llength [dbGet -e -p2 top.insts.cell.name $master]]"; continue}
  set p [dbGet -p top.insts.name $best]
  set net [lindex [dbGet [dbGet -p $p.instTerms.name $best/Q].net.name] 0]
  while {[dbGet -e top.insts.name sce334_qninv_$k] ne ""} {incr k}
  set qn sce334_qn_$k; set inv sce334_qninv_$k
  addNet $qn; detachTerm $best Q; attachTerm $best QN $qn
  addInst -cell INVX1 -inst $inv -loc [lindex [dbGet $p.pt] 0]
  attachTerm $inv A $qn; attachTerm $inv Y $net
  lappend invs $inv
  puts "V7 QN $master $best setup $bsetup hold $bhold net $net"
  incr k
}
foreach i [concat [dbGet -e top.insts.name sce334_qninv_*] ] {
  dbSet [dbGet -p top.insts.name $i].dontTouch true
  foreach q [dbGet -e [dbGet -p top.insts.name $i].instTerms.net.name] {
    foreach d [dbGet -e [dbGet -p [dbGet -p top.nets.name $q].instTerms.isOutput 1].inst.name] { dbSet [dbGet -p top.insts.name $d].dontTouch true }
  }
}
set invs [concat $invs $rinvs]
if {[llength $invs] || $qmoved || [llength $QNM2] != [llength $QNM]} {
  if {[llength $invs] == 0 || [catch {refinePlace -inst $invs} e]} {refinePlace -eco true}
  if {![info exists ::env(PREROUTE)]} { ecoRoute; extractRC }
}
tsum qnfix
