source $::env(SIHOME)/lib.tcl
restoreDesign $::env(W2_DB).dat SCE
setMultiCpuUsage -localCpu 4
setAnalysisMode -analysisType onChipVariation -cppr both
setExtractRCMode -engine postRoute -coupled true
setDelayCalMode -SIAware true
source $::env(SIHOME)/a76.tcl
a1_mode pr_trim_reload
a1_enable score_restore
foreach {lib cd} {lib_min fast lib_max slow} {
    set siFiles [get_library_set -si $lib]
    puts "A1_LIB $lib $siFiles"
    if {$::env(ARM) eq "cdb"} {
        if {[file tail [lindex $siFiles 0]] ne "$cd.cdB"} {error "missing $cd.cdB"}
    } elseif {[llength $siFiles]>0} {error "unexpected noise model $siFiles"}
}
extractRC
set ::dsr [dbGet [dbGet -p2 top.insts.cell.name sram_1024x8_t13].name]
if {[llength $::dsr]!=28} {error "expected 28 SRAMs"}
foreach group {r2o reg2reg ICGE SRAMQ_L WINB} {
    catch {setPathGroupOptions $group -slackAdjustment 0}
}
reportPathGroupOptions > groups.rpt
update_constraint_mode -name func_mode -sdc_files [list $::env(HOME)/.local/state/r1540x/w4-exec/T3_1.560.sdc]
set_interactive_constraint_modes [all_constraint_modes -active]
reset_clock_latency -source [get_ports i_clk] -clock [get_clocks i_clk]
set_propagated_clock [all_clocks]
set_interactive_constraint_modes {}
set_analysis_view -setup {av_max} -hold {av_min}
# O2 12/17 (MAIN): r2r violator census at each PER (O3 sta1580 method) + SRAM->iqr worst slack; SI on + A76, unc 0
foreach per $::env(PERS) {
  g2per $per
  set fo [open $::env(OUT).$per.tsv w]
  puts $fo "launch\tcapture\tslack\tlaunch_clk\tcapture_clk\tdata"
  set n 0
  foreach_in_collection p [report_timing -late -from [all_registers] -to [all_registers] -max_paths 200000 -nworst 1 -unique_pins -max_slack 0 -collection] {
    puts $fo "[get_object_name [get_property $p launching_point]]\t[get_object_name [get_property $p capturing_point]]\t[get_property $p slack]\t[get_property $p launching_clock_latency]\t[get_property $p capturing_clock_latency]\t[get_property $p arrival]"; incr n
  }
  close $fo
  set sp [report_timing -late -from [get_pins -of_objects [get_cells $::dsr] -filter "lib_pin_name==CLK"] -to [get_pins -quiet iqr_reg_*/D] -max_paths 1 -collection]
  set sq [expr {[sizeof_collection $sp] ? [get_property $sp slack] : "NA"}]
  set se [expr {[sizeof_collection $sp] ? [get_object_name [get_property $sp capturing_point]] : "-"}]
  puts "O2CENSUS per $per n $n wns [r2rw] icgE [icge] sramin [sramin] tbout [tbo] low [low] sram2iqr $sq $se"
}
exit
