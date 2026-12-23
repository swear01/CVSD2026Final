# LVS repair: fa_reg_1__7_ was the only EDFFTRXL (QN open in every instance, no QN port in the layout); E is tied high, so DFFTRX4 with the same D CK RN Q does the same
set PINS {fa_reg_1__7_/D fa_reg_1__7_/RN ia_reg_2__2_/D fo1_reg/D ufr_reg_4_/D IMG_4__u_img/A[3] IMG_5__u_img/A[3] IMG_7__u_img/A[5] IMG_7__u_img/A[6] u_dp/ge6_reg_5_/D}
setEcoMode -refinePlace false -updateTiming false
set i fa_reg_1__7_; set ip [dbGet -p top.insts.name $i]; if {[dbGet $ip.cell.name] ne "EDFFTRXL"} {error "wrong cell"}
foreach p {D CK RN Q E} { set PN($p) [lindex [dbGet [dbGet -p2 $ip.instTerms.cellTerm.name $p].net.name] 0]; if {$PN($p) eq "" || $PN($p) eq "0x0"} {error "pin $p open"} }
set tie [lindex [dbGet [dbGet -p [dbGet -p top.nets.name $PN(E)].instTerms.isOutput 1].inst.name] 0]; if {![string match V7_TIE*LTIEHI* $tie]} {error "E is not tied high: $tie"}
lassign [lindex [dbGet $ip.pt] 0] x y; set o [dbGet $ip.orient]; puts "NE swap $i at $x $y $o nets [array get PN] tie $tie"
foreach p {D CK RN Q E} { detachTerm $i $p }; deleteInst $i; addInst -cell DFFTRX4 -inst $i; foreach p {D CK RN Q} { attachTerm $i $p $PN($p) }; placeInstance $i $x $y $o -placed
if {[llength [dbGet -e [dbGet -p top.nets.name $PN(E)].instTerms]] == 1} { deleteInst $tie; deleteNet $PN(E); puts "NE removed the tie cell $tie without load" }
foreach p {D CK RN Q} { puts "NE $i $p on [lindex [dbGet [dbGet -p2 [dbGet -p top.insts.name $i].instTerms.cellTerm.name $p].net.name] 0]" }
refinePlace -preserveRouting true; setEcoMode -refinePlace true; puts "NE placed $i [dbGet [dbGet -p top.insts.name $i].pt] [dbGet [dbGet -p top.insts.name $i].cell.name]"
