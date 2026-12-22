# netlist equivalence: REF = synthesis netlist, IMP = layout netlist (SCE_pr.v). Run in a scratch dir holding the .db files:  REF=.. IMP=.. OUT=.. fm_shell -f fm.tcl
set_app_var sh_enable_page_mode false
catch {set_app_var verification_clock_gate_hold_mode any}
catch {set_app_var verification_clock_gate_edge_analysis true}
set_app_var hdlin_unresolved_modules black_box
read_db -technology_library slow.db
read_verilog -container r -libname WORK $::env(REF); set_top r:/WORK/SCE
read_verilog -container i -libname WORK $::env(IMP); set_top i:/WORK/SCE
match; report_unmatched_points > $::env(OUT).unmatched
if {[verify]} {puts "FM RESULT PASS"} else {puts "FM RESULT FAIL"; report_failing_points > $::env(OUT).failing; report_aborted_points > $::env(OUT).aborted}
report_status
exit
