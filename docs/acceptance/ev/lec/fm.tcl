set_app_var synopsys_auto_setup true
set_app_var hdlin_unresolved_modules black_box
set_app_var verification_clock_gate_hold_mode COLLAPSE_ALL_CG_CELLS
set_app_var verification_failing_point_limit 0
read_db -technology_library {./slow.db ./sram_1024x8_t13_slow_syn.db}
read_verilog -container r -libname WORK -netlist ./SCE_syn.v
set_top r:/WORK/SCE
read_verilog -container i -libname WORK -netlist ./SCE_pr.v
set_top i:/WORK/SCE
set_black_box r:/*/sram_1024x8_t13
set_black_box i:/*/sram_1024x8_t13
match
report_unmatched_points -status unread > unmatched.rpt
report_unmatched_points > unmatched_all.rpt
set ok [verify]
report_status > status.rpt
report_failing_points > failing.rpt
report_unverified_points > unverified.rpt
analyze_points -failing > analyze.rpt
report_aborted_points > aborted.rpt
puts "O1_VERIFY_RESULT $ok"
exit
