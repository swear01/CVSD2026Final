source common.tcl
source a76.tcl
restoreDesign DBS/pr_trim.dat SCE
setMultiCpuUsage -localCpu 3
if {$::env(ARM) eq "a76"} {a1_mode routed}
audit_groups original
purge
setAnalysisMode -analysisType onChipVariation -cppr both
setExtractRCMode -engine postRoute -coupled true
setSIMode -reset
a1_enable sta_init
update_constraint_mode -name func_mode -sdc_files [list [file normalize SCE_apr.sdc]]
set_interactive_constraint_modes [all_constraint_modes -active]
reset_clock_latency -source [get_ports i_clk] -clock [get_clocks i_clk]
set_propagated_clock [all_clocks]
set_interactive_constraint_modes {}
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
source edit.tcl
gate_mode presave
saveDesign pkg/final
extractRC
gate_mode sta
timeDesign -postRoute -prefix SCE_postRoute -outDir pkg/rpt/timingReports
timeDesign -postRoute -hold -prefix SCE_postRoute -outDir pkg/rpt/timingReports
report_timing -late -max_paths 10 -nworst 1 -path_type full_clock > out/setup.rpt
report_timing -early -max_paths 10 -nworst 1 -path_type full_clock > out/hold.rpt
saveNetlist pkg/chk/SCE_pr.v -excludeCellInst {FILL64 FILL32 FILL16 FILL8 FILL4 FILL2 FILL1 ANTENNA}
set_analysis_view -setup {av_max} -hold {av_min}
gate_mode sdf
write_sdf -max_view av_max -min_view av_min pkg/chk/SCE_pr.sdf
gate_mode postsdf
summaryReport -noHtml -outfile pkg/rpt/summaryReport.rpt
streamOut pkg/chk/SCE.gds -mapFile library/streamOut.map -libName DesignLib -merge {library/gds/tsmc13gfsg_fram.gds sram_1024x8_t13/sram_1024x8_t13.gds} -units 1000 -mode ALL
saveNetlist pkg/chk/SCE_pg.v -phys -excludeLeafCell -exportTopPGNets
defOut -floorplan -netlist -routing out/geometry_final.def
verify FINAL
puts "A1_TA_DONE"
