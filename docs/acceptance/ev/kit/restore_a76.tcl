source common.tcl
source $::env(SEALDIR)/04_APR/final
setMultiCpuUsage -localCpu 4
audit_groups restored 1
check_si restored
foreach p [get_property [get_clocks i_clk] period] {if {abs($p-2.9)>1e-6} {error "period"}}
foreach opt {-setup_slack -hold_slack} {if {[getSIMode $opt -quiet]!=3.0} {error "mode drift"}}
if {[getSIMode -separate_delta_delay_on_data -quiet]} {error "delta setting mismatch"}
setAnalysisMode -analysisType onChipVariation -cppr both
extractRC
set_analysis_view -setup {av_max} -hold {av_min av_max}
check_si timing
audit_groups timing 1
timeDesign -postRoute -prefix SCE_postRoute -outDir out/timingReports
timeDesign -postRoute -hold -prefix SCE_postRoute -outDir out/timingReports
checkPlace out/placement.rpt
saveNetlist out/SCE_pr.v -excludeCellInst {FILL64 FILL32 FILL16 FILL8 FILL4 FILL2 FILL1 ANTENNA}
set_analysis_view -setup {av_max} -hold {av_min}
audit_groups sdf 1
check_si sdf
write_sdf -max_view av_max -min_view av_min out/SCE_pr.sdf
saveNetlist out/SCE_pg.v -phys -excludeLeafCell -exportTopPGNets
defOut -floorplan -netlist -routing out/geometry_final.def
report_path_groups > out/final_groups.rpt
puts "A2 DONE"
