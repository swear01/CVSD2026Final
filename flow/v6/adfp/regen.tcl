# restore the submitted APR database and write every required report / output again
source 04_APR/final
setMultiCpuUsage -localCpu 8
file mkdir regen
setAnalysisMode -analysisType onChipVariation -cppr both
setExtractRCMode -engine postRoute -coupled true
set_analysis_view -setup {av_max} -hold {av_min av_max}
extractRC
timeDesign -postRoute -prefix SCE_postRoute -outDir regen/timingReports
timeDesign -postRoute -hold -prefix SCE_postRoute -outDir regen/timingReports
report_min_pulse_width -violation_only > regen/min_pulse_width.rpt
report_constraint -all_violators -check_type {pulse_width clock_period} > regen/clock_checks.rpt
saveNetlist regen/SCE_pr.v -excludeCellInst {FILL64 FILL32 FILL16 FILL8 FILL4 FILL2 FILL1 ANTENNA}
set_analysis_view -setup {av_max} -hold {av_min}
write_sdf -max_view av_max -min_view av_min regen/SCE_pr.sdf
summaryReport -noHtml -outfile regen/summaryReport.rpt
clearDrc; verify_drc -limit 1000 -report regen/SCE.geom.rpt
clearDrc; verifyConnectivity -type all -error 1000 -warning 1000 -report regen/SCE.conn.rpt
clearDrc; verifyProcessAntenna -report regen/SCE.antenna.rpt -error 1000
puts "V6_REGEN_DONE"
exit
