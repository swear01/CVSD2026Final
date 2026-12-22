restoreDesign DBS/final.dat SCE; setMultiCpuUsage -localCpu 2
report_path_groups > out/path_groups.rpt
puts "V7R TARGETSLACK setup [getOptMode -setupTargetSlack -quiet] hold [getOptMode -holdTargetSlack -quiet]"
puts "V7R CLOCK period [get_property [get_clocks i_clk] period] unc [get_property [get_clocks i_clk] setup_uncertainty]"
setExtractRCMode -engine postRoute -coupled true
extractRC
timeDesign -postRoute -prefix SCE_postRoute -outDir out/timingReports
timeDesign -postRoute -hold -prefix SCE_postRoute -outDir out/timingReports
report_min_pulse_width -violation_only > out/min_pulse_width.rpt
report_constraint -all_violators -check_type {pulse_width clock_period} > out/clock_checks.rpt
summaryReport -noHtml -outfile out/summaryReport.rpt
clearDrc; verify_drc -limit 1000 -report out/SCE.geom.rpt
clearDrc; verifyConnectivity -type all -error 1000 -warning 1000 -report out/SCE.conn.rpt
clearDrc; verifyProcessAntenna -report out/SCE.antenna.rpt -error 1000
clearDrc; checkPlace out/checkplace.rpt
saveNetlist out/SCE_pr.v -excludeCellInst {FILL64 FILL32 FILL16 FILL8 FILL4 FILL2 FILL1 ANTENNA}
saveNetlist out/SCE_pg.v -phys -excludeLeafCell -exportTopPGNets
defOut -floorplan -netlist -routing out/geometry_final.def
write_sdf -max_view av_max -min_view av_min out/SCE_pr.sdf
streamOut out/SCE.gds -mapFile library/streamOut.map -libName DesignLib -merge {library/gds/tsmc13gfsg_fram.gds sram_1024x8_t13/sram_1024x8_t13.gds} -units 1000 -mode ALL
puts "V7R DONE"
exit
