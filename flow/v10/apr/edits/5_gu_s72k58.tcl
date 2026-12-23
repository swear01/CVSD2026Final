# ICV DRC repair (M1.S.3 near 134.0,1127.81, not seen by verify_drc) on gu_s72j58: the data cell there gets another size; jrun_reg DFFXL > DFFX1 (DFFXL would be a type with QN open in all instances); leftover protection of 8 data cells released
set PINS {fa_reg_1__7_/D jrun_reg/D fo1_reg/D ufr_reg_4_/D IMG_4__u_img/A[3] IMG_5__u_img/A[3] IMG_7__u_img/A[5] IMG_7__u_img/A[6] ia_reg_2__2_/D}
foreach pki [dbGet -e -p top.insts.dontTouch true] { set n [lindex [dbGet $pki.name] 0]; if {[regexp {^u_dp/klq_reg_|^V7_NET_} $n]} {dbSet $pki.dontTouch none; puts "NE released $n [dbGet $pki.dontTouch]"} }
proc cw {m} { lindex [dbGet [dbGet -p head.libCells.name $m].size] 0 0 }
setEcoMode -LEQCheck false -refinePlace false -updateTiming false
foreach o [dbQuery -areas {120 1120 148 1136} -objType inst] { puts "NE near [dbGet $o.name] [dbGet $o.cell.name] [dbGet $o.box] [dbGet $o.orient]" }
set hit {}; foreach o [dbQuery -areas {133.7 1127.5 134.3 1128.1} -objType inst] { lappend hit $o }
puts "NE hit [lmap o $hit {list [dbGet $o.name] [dbGet $o.cell.name]}]"
set done ""; foreach o $hit { set i [lindex [dbGet $o.name] 0]; set m [dbGet $o.cell.name]; if {$done ne "" || [regexp {^(TLAT|CLK|DFF|FILL|ANT|sram)} $m] || ![regexp {^(.*X)([0-9]+)$} $m -> b z] || [regexp {(^|/)CTS_|V7_PAIR} $i]} continue
  puts [format "NE try %s %s worst reg %+.3f gate %+.3f through %+.3f" $i $m [sl -late -to [all_registers]] [icge] [sl -late -through [get_pins -of [get_cells $i] -filter "direction==out"]]]
  set best ""; set bs -9; foreach y {1 2 3 4 6 8 10 12} { if {$y == $z || [dbGet -e head.libCells.name ${b}$y] eq "" || [cw ${b}$y] > [cw $m]+0.001} continue; ecoChangeCell -inst $i -cell ${b}$y; set a [expr {min([sl -late -to [all_registers]],[icge])}]; set t [sl -late -through [get_pins -of [get_cells $i] -filter "direction==out"]]
    puts [format "NE try %s %s worst %+.3f through %+.3f" $i ${b}$y $a $t]; if {$a > $bs+0.0005 || ($a > $bs-0.0005 && $t > $bt)} {set bs $a; set bt $t; set best ${b}$y}; ecoChangeCell -inst $i -cell $m }
  if {$best ne ""} {ecoChangeCell -inst $i -cell $best; set done $i; puts "NE repair $i $m > $best"} }
if {$done eq ""} {error "no cell changed at the DRC spot"}
ecoChangeCell -inst jrun_reg -cell DFFX1; refinePlace -preserveRouting true; setEcoMode -refinePlace true; foreach q [list $done jrun_reg] {puts "NE placed $q [dbGet [dbGet -p top.insts.name $q].pt] [dbGet [dbGet -p top.insts.name $q].cell.name]"}
