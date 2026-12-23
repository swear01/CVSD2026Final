# RTL against the synthesis netlist (RTL without DBG): the five RTL files, SCE_syn.v, default.svf of that synthesis, slow.db and the SRAM .db in the current folder; TAG names the reports
set_app_var sh_enable_page_mode false
set_app_var synopsys_auto_setup true
set_svf default.svf
set_app_var hdlin_ignore_full_case false
set_app_var verification_set_undriven_signals synthesis
set_app_var verification_clock_gate_hold_mode LOW
set_app_var verification_clock_gate_edge_analysis true
read_db -technology_library [glob *.db]
read_sverilog -container r -libname WORK {top.v dp.v farr.v meet.v bt.v}; set_top r:/WORK/SCE
read_verilog -container i -libname WORK SCE_syn.v; set_top i:/WORK/SCE
report_black_boxes > $::env(TAG).bbox
match; report_unmatched_points > $::env(TAG).unmatched
if {[verify]} {puts "FM RESULT PASS"} else {puts "FM RESULT FAIL"; report_failing_points > $::env(TAG).failing; report_aborted_points > $::env(TAG).aborted}
report_status; report_guidance -summary > $::env(TAG).guide; report_setup_status > $::env(TAG).setup
exit
