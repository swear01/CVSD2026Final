source common.tcl
source a76.tcl
restoreDesign DBS/src.dat SCE
setMultiCpuUsage -localCpu 3
audit_groups original 1
check_si initial
a1_mode initial
setAnalysisMode -analysisType onChipVariation -cppr both
setExtractRCMode -engine postRoute -coupled true
set_analysis_view -setup {av_max} -hold {av_min av_max}
proc gate_mode {tag} {
    a1_mode $tag
    check_si $tag
    audit_groups $tag 1
    foreach {attr expected} {period 2.90 setup_uncertainty 0.10} {
        set value [get_property [get_clocks i_clk] $attr]
        if {![llength $value]} {error "missing $attr"}
        foreach v $value {
            if {abs($v-$expected)>0.000001} {error "$tag $attr $value"}
        }
    }
}
source eco.tcl
puts "O3 ECO APPLIED"
gate_mode presave
saveDesign pkg/final
extractRC
gate_mode sta
timeDesign -postRoute -prefix SCE_postRoute -outDir pkg/rpt/timingReports
timeDesign -postRoute -hold -prefix SCE_postRoute -outDir pkg/rpt/timingReports
report_timing -late -max_paths 10 -nworst 1 -path_type full_clock > out/setup.rpt
report_timing -early -max_paths 10 -nworst 1 -path_type full_clock > out/hold.rpt
foreach {pin report} {sqr_reg_2__0_/D sqr20 winbase_reg_6__0_/D win6_0 winbase_reg_0__5_/D win0_5 winbase_reg_0__8_/D win0_8} {
    catch {report_timing -late -to [get_pins $pin] -max_paths 2 -nworst 2 -path_type full_clock -net -format {instance cell pin arc fanout load slew delay arrival} > out/$report.rpt}
}
saveNetlist pkg/chk/SCE_pr.v -excludeCellInst {FILL64 FILL32 FILL16 FILL8 FILL4 FILL2 FILL1 ANTENNA}
set_analysis_view -setup {av_max} -hold {av_min}
gate_mode sdf
write_sdf -max_view av_max -min_view av_min pkg/chk/SCE_pr.sdf
gate_mode postsdf
summaryReport -noHtml -outfile pkg/rpt/summaryReport.rpt
streamOut pkg/chk/SCE.gds -mapFile library/streamOut.map -libName DesignLib -merge {library/gds/tsmc13gfsg_fram.gds sram_1024x8_t13/sram_1024x8_t13.gds} -units 1000 -mode ALL
saveNetlist pkg/chk/SCE_pg.v -phys -excludeLeafCell -exportTopPGNets
defOut -floorplan -netlist -routing out/geometry_final.def
if {![verify FINAL]} {error "physical failure"}
# O3 next-round guide: STA @1.600 SI+A76 unc 0 (G2-style), after all signoff outputs are written
source /home/user/.agent-worktrees/cvsd-final-sce-main/exp/o2/w160/sion/lib.tcl
foreach group {r2o reg2reg ICGE SRAMQ_L WINB} { catch {setPathGroupOptions $group -slackAdjustment 0} }
update_constraint_mode -name func_mode -sdc_files [list $::env(HOME)/.local/state/r1540x/w4-exec/T3_1.560.sdc]
set ::dsr [dbGet [dbGet -p2 top.insts.cell.name sram_1024x8_t13].name]
g2per 1.600
a1_mode guide1600
line O3_GUIDE
set ps [report_timing -late -max_paths 100000 -nworst 1 -unique_pins -max_slack 0.005 -collection]
set fh [open out/ends.tsv w]
foreach_in_collection p $ps { puts $fh [format "%.4f\t%s\t%s" [get_property $p slack] [gp $p launching_point] [gp $p capturing_point]] }
close $fh
puts "O3 ENDS [sizeof_collection $ps]"
report_timing -late -max_paths 400 -nworst 1 -unique_pins -max_slack 0.005 -path_type full_clock -net -format {instance cell pin arc fanout load slew delay arrival} > out/paths.rpt
puts "O3_TA_DONE"
