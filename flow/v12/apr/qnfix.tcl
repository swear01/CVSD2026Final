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
# a type with one Q-only instance and no sibling type to move to (v74_A: DFFTRX1 tmg_reg_1_): one load of the Q net, the one with the most slack, is driven by QN -> INVX1 instead, the other loads stay on Q. Uses both pins, clock pin untouched.
proc qnsplit {m} { foreach p [dbGet -e -p2 top.insts.cell.name $m] { set i [dbGet $p.name]
  set qt [dbGet -e -p $p.instTerms.name $i/Q]; if {$qt eq "" || [dbGet $qt.net] eq "0x0"} continue
  set net [lindex [dbGet $qt.net.name] 0]; set l {}
  foreach t [dbGet -e -p [dbGet -p top.nets.name $net].instTerms.isInput 1] { set n [lindex [dbGet $t.name] 0]; set s [get_property [report_timing -late -through [get_pins $n] -collection -max_paths 1] slack]; if {$s eq ""} {set s 9}; lappend l [list $n $s] }
  if {[llength $l] < 2} {puts "V7 QNSPLIT $m $i has [llength $l] load on $net, not possible"; continue}
  lassign [lindex [lsort -real -decreasing -index 1 $l] 0] pin s; set k 0; while {[dbGet -e top.insts.name sce334_qninv_$k] ne ""} {incr k}
  set inv sce334_qninv_$k; set tn [lindex [split $pin /] end]; set ti [string range $pin 0 end-[expr {[string length $tn]+1}]]
  addNet sce334_qn_$k; addNet sce334_qs_$k; attachTerm $i QN sce334_qn_$k; addInst -cell INVX1 -inst $inv -loc [lindex [dbGet $p.pt] 0]; attachTerm $inv A sce334_qn_$k; attachTerm $inv Y sce334_qs_$k
  detachTerm $ti $tn; attachTerm $ti $tn sce334_qs_$k; dbSet [dbGet -p top.insts.name $inv].dontTouch true; dbSet $p.dontTouch true
  puts "V7 QNSPLIT $m $i: load $pin (slack $s) of [llength $l] on $net now from QN + $inv"; return $inv }
  foreach p [dbGet -e -p2 top.insts.cell.name $m] { set i [dbGet $p.name]; set qt [dbGet -e -p $p.instTerms.name $i/Q]; if {$qt eq "" || [dbGet $qt.net] eq "0x0"} continue; return [qndummy $i] }
  return "" }
# last way (cd5850dd, gapi12_7272: one EDFFTRXL with one load, no sibling): QN drives the input of one INVX1 whose output is open; Q and its load stay as they are
proc qndummy {i} { set p [dbGet -p top.insts.name $i]; set k 0; while {[dbGet -e top.insts.name sce334_qninv_$k] ne ""} {incr k}
  set inv sce334_qninv_$k; addNet sce334_qn_$k; attachTerm $i QN sce334_qn_$k; addInst -cell INVX1 -inst $inv -loc [lindex [dbGet $p.pt] 0]; attachTerm $inv A sce334_qn_$k
  dbSet [dbGet -p top.insts.name $inv].dontTouch true; dbSet $p.dontTouch true; puts "V7 QNDUMMY [dbGet $p.cell.name] $i: QN -> $inv, output open"; return $inv }
set QNM [envd QNM auto]; if {$QNM eq "auto"} {set QNM [qnunused]}
puts "V7 QN masters to fix: $QNM"
stage qnfix
catch {deleteFiller -prefix FILLER}
# worst setup slack per register end, all ends up to 0.15 at P: compared before / after this step (6f106ae6, 12/23: an added INVX1 on a long SRAM-to-flop or flop-to-SRAM net cost 0.1)
proc qnends {} { set k [expr {$::P-[lindex [get_property [get_clocks i_clk] period] 0]+0.1-$::padj}]; set d {}
  foreach_in_collection x [report_timing -collection -late -to [all_registers] -max_paths 30000 -nworst 1 -max_slack [expr {0.15-$k}]] { dict set d [get_object_name [get_property $x capturing_point]] [expr {[get_property $x slack]+$k}] }; return $d }
if {[catch {set qnbef [qnends]} qnerr]} {puts "V7 QNCMP before failed: $qnerr"; set qnbef {}}
# first choice: DFFX* whose QN no instance uses -> DFFQX* of the same strength (no QN pin, one site narrower or more), so no inverter is needed
set qndffq 0
if {[envd QNQ 1]} { foreach master $QNM {
  if {![regexp {^DFF(X[0-9]+|XL)$} $master -> sz] || [pinused $master QN]} continue
  set to DFFQ$sz; if {[dbGet -e -p head.libCells.name $to] eq ""} {puts "V7 QNQ no $to"; continue}
  set l {}; foreach p [dbGet -e -p2 top.insts.cell.name $master] { lappend l [dbGet $p.name] }
  if {[llength $l] > [envd QNQMAX 40]} {puts "V7 QNQ $master has [llength $l] instances, left to the inverter step"; continue}
  foreach i $l { dbSet [dbGet -p top.insts.name $i].dontTouch false; setEcoMode -LEQCheck false; ecoChangeCell -inst $i -cell $to -pinMap {D D CK CK Q Q}; setEcoMode -LEQCheck true; puts "V7 QNQ $i $master -> $to"; incr qndffq } } }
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
  if {$nq < 2 || [pinused $master QN]} { if {![qnswap $master]} { set x [qnsplit $master]; if {$x ne ""} {lappend invs $x} } } else { lappend QNM2 $master }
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
if {[llength $invs] || $qmoved || $qndffq || [llength $QNM2] != [llength $QNM]} {
  if {[llength $invs] == 0 || [catch {refinePlace -inst $invs} e]} {refinePlace -eco true}
  if {![info exists ::env(PREROUTE)]} { ecoRoute; extractRC }
}
tsum qnfix
# every inverter this step added, with the net it drives: fan-out, half perimeter of its pins, load, slack
if {[catch { foreach i [concat [dbGet -e top.insts.name sce334_qninv_*] [dbGet -e top.insts.name sce334_qrinv_*]] {
  set yt [dbGet -e -p [dbGet -p top.insts.name $i].instTerms.name $i/Y]; if {$yt eq "" || [dbGet $yt.net] eq "0x0"} {puts "V7 QNINV $i output open (dummy load on QN)"; continue}
  set n [lindex [dbGet [dbGet -p [dbGet -p top.insts.name $i].instTerms.name $i/Y].net.name] 0]; set xs {}; set ys {}
  foreach q [dbGet [dbGet -p top.nets.name $n].instTerms.pt] { lappend xs [lindex $q 0]; lappend ys [lindex $q 1] }; set xs [lsort -real $xs]; set ys [lsort -real $ys]
  puts [format "V7 QNINV %s %s net %s pins %d half-perimeter %.0f um slack %+.3f" $i [dbGet [dbGet -p top.insts.name $i].cell.name] $n [llength $xs] [expr {[lindex $xs end]-[lindex $xs 0]+[lindex $ys end]-[lindex $ys 0]}] \
    [expr {[get_property [report_timing -collection -late -through [get_pins $i/Y] -max_paths 1] slack]+$::P-[lindex [get_property [get_clocks i_clk] period] 0]+0.1-$::padj}]] } } qnerr]} {puts "V7 QNINV failed: $qnerr"}
if {[catch { set qnaft [qnends]; set qnl {}; dict for {e x} $qnaft { set o [expr {[dict exists $qnbef $e] ? [dict get $qnbef $e] : 0.15}]; if {$x-$o < -0.010} {lappend qnl [list $e $o $x]} }
  set qnl [lsort -real -index 2 $qnl]; puts "V7 QNCMP ends below 0.15 before [dict size $qnbef] after [dict size $qnaft]; worse by more than 0.010: [llength $qnl], of these below 0: [llength [lsearch -all -inline -index 2 -regexp $qnl {^-}]]"
  foreach q [lrange $qnl 0 14] { puts [format "V7 QNCMP %s %+.3f -> %+.3f" {*}$q] } } qnerr]} {puts "V7 QNCMP failed: $qnerr"}
flush stdout
