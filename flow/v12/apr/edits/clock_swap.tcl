# swap.tcl: only listed clock leaf swaps on a routed state. env D run dir, IN, OUT, SWAPS (lines: INSTANCE OLDCELL NEWCELL)
restoreDesign $env(D)/DBS/$env(IN).dat SCE; setMultiCpuUsage -localCpu 4
setExtractRCMode -engine postRoute -coupled true; setDelayCalMode -SIAware true; set_analysis_view -setup {av_max} -hold {av_min av_max}
setOptMode -setupTargetSlack 0 -holdTargetSlack 0
proc inst {i} { dbGet -e -p top.insts.name $i }
proc nets {i} { set r {}; foreach t [dbGet [inst $i].instTerms] {lappend r "[dbGet $t.name]=[dbGet $t.net.name]:[llength [dbGet $t.net.instTerms]]"}; return [lsort $r] }
set L {}; set f [open $env(SWAPS)]; foreach l [split [read $f] \n] {if {[llength $l] == 3} {lappend L $l}}; close $f; if {[llength $L] < 1 || [llength $L] > 5} {puts "SWP FAIL [llength $L] swaps"; exit 2}
foreach l $L { lassign $l i o c; set p [inst $i]; if {$p eq "" || [dbGet $p.cell.name] ne $o} {puts "SWP FAIL $i is [dbGet -e $p.cell.name], not $o"; exit 2}; if {![regexp {^(CLK)?(INV|BUF)X[0-9]+$} $o - - a] || ![regexp {^(CLK)?(INV|BUF)X[0-9]+$} $c - - b] || $a ne $b || [string match *PAIR* $i]} {puts "SWP FAIL $l"; exit 2}
  foreach n [dbGet [dbGet -p $p.instTerms.isOutput 1].net.instTerms.inst.cell.name] {if {[string match sram* $n]} {puts "SWP FAIL $i drives an SRAM"; exit 2}} }
set pall {}; foreach p [dbGet top.insts] {set XY([lindex [dbGet $p.name] 0]) "[dbGet $p.pt] [dbGet $p.orient] [dbGet $p.pStatus]"}
saveNetlist $env(D)/out/$env(OUT)_clkswap_before.v -excludeLeafCell
setEcoMode -honorDontTouch false -honorDontUse false -updateTiming false -refinePlace false -honorFixedStatus false -LEQCheck true
foreach l $L { lassign $l i o c; set p [inst $i]; set st [dbGet $p.pStatus]; set sc [dbGet -e $p.pStatusCTS]; set dt [dbGet $p.dontTouch]; set nb [nets $i]
  dbSet $p.pStatus placed; catch {dbSet $p.pStatusCTS unset}
  ecoChangeCell -inst $i -cell $c
  set p [inst $i]; dbSet $p.pStatus $st; catch {dbSet $p.pStatusCTS $sc}; if {[dbGet $p.dontTouch] ne $dt} {catch {dbSet $p.dontTouch $dt}}
  puts "SWP $i $o -> [dbGet $p.cell.name] status $st -> [dbGet $p.pStatus], cts $sc -> [dbGet -e $p.pStatusCTS], dontTouch $dt -> [dbGet $p.dontTouch], nets same [expr {$nb eq [nets $i]}], box [dbGet $p.box]"; if {[dbGet $p.cell.name] ne $c || $nb ne [nets $i] || [dbGet $p.pStatus] ne $st} {puts "SWP FAIL $i"; exit 2} }
saveNetlist $env(D)/out/$env(OUT)_clkswap_after.v -excludeLeafCell
set k 0; foreach p [dbGet top.insts] {set n [lindex [dbGet $p.name] 0]; if {$XY($n) ne "[dbGet $p.pt] [dbGet $p.orient] [dbGet $p.pStatus]"} {incr k; puts "SWP placement changed $n $XY($n) -> [dbGet $p.pt] [dbGet $p.orient] [dbGet $p.pStatus]"}}; puts "SWP cells with another place or status: $k"
checkPlace place.rpt
set h [open swaps_full.txt w]; puts $h "INSTANCE\tOLDCELL\tNEWCELL\tINPUT_NET\tOUTPUT_NET\tN_SINKS\tSINKS"; foreach l $L { lassign $l i o c; set p [inst $i]; set a [dbGet -p $p.instTerms.isInput 1]; set y [dbGet -p $p.instTerms.isOutput 1]; set k [dbGet [dbGet -p $y.net.instTerms.isInput 1].name]; puts $h "$i\t$o\t$c\t[dbGet $a.net.name]\t[dbGet $y.net.name]\t[llength $k]\t[join $k ,]" }; close $h
setNanoRouteMode -routeWithTimingDriven false -routeWithSiDriven true -routeInsertAntennaDiode true -routeAntennaCellName ANTENNA -drouteFixAntenna true
ecoRoute; extractRC; clearDrc; verify_drc -limit 1000 -report drc.rpt > /dev/null; set nd [llength [dbGet -e top.markers]]; puts "SWP drc $nd"
if {$nd > 0} { ecoRoute -fix_drc; extractRC; clearDrc; verify_drc -limit 1000 -report drc.rpt > /dev/null; puts "SWP drc after fix [llength [dbGet -e top.markers]]" }
timeDesign -postRoute -prefix swap -outDir tr
saveNetlist $env(D)/out/st_$env(OUT).v -excludeLeafCell; saveDesign $env(D)/DBS/$env(OUT); puts "SWP saved"; exit
