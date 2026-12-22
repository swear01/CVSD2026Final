# [course template lines removed]
link

# [course template lines removed]

### YOU CAN ONLY MODIFY HERE ###
# [course template lines removed]
set_clock_gating_objects -exclude [get_cells -quiet {wdp_reg* lastl_reg* lastj_reg* nR_reg* q0row_reg* q0k_reg* q0v_reg* nseam_reg* pend_reg* p_reg* orec_reg* rem_hi_reg* tdd_reg* lj1_reg* th_reg*}]
set_dont_use [get_lib_cells */TLATNTSCA*]
set_clock_gating_style -sequential_cell latch -positive_edge_logic {integrated:TLATNCAX12} -control_point none -minimum_bitwidth 4 -max_fanout 32
# [course template lines removed]
set_dont_touch [get_cells -hierarchical -filter "full_name=~*u365_os || full_name=~*u365_r4 || full_name=~*u365_fq || full_name=~*u365_po || full_name=~*u365_rdq || full_name=~*u365_rdo"]
set_size_only [get_cells -hierarchical -filter "full_name=~*u365_ro || full_name=~*u365_hd || full_name=~*u365_sn || full_name=~*u365_dn || full_name=~*u365_rdd || full_name=~*u365_rdn"]
set_dont_touch [get_cells -hierarchical -filter "full_name=~*u3_st || full_name=~*u3_or || full_name=~*u3_tp || full_name=~*u3_ic || full_name=~*u3_tq || full_name=~*u3_ps || full_name=~*u370_ig || full_name=~*u370_pg || full_name=~*u370_cf || full_name=~*u370_rt || full_name=~*u370_tn || full_name=~*u370_sn || full_name=~*u370_dp || full_name=~*u370_rl"]
set_dont_touch [get_cells -hierarchical -filter "full_name=~*u393_tz || full_name=~*u393_trq"]
set_dont_retime [get_cells -hierarchical -filter "full_name=~tlr_reg*"]
set_critical_range 0.40 [current_design]
# UNC-PROBE (not for shipping without a ruling; TA 991248): optimise with setup uncertainty 0.30 (tighten only)
set_clock_uncertainty -setup 0.30 [get_clocks i_clk]
compile_ultra -gate_clock -timing_high_effort_script
compile_ultra -incremental -retime
compile_ultra -incremental -retime
compile_ultra -incremental -retime
compile_ultra -incremental -retime
compile_ultra -incremental -retime
compile_ultra -incremental -retime
compile_ultra -incremental -retime
compile_ultra -incremental -retime
compile_ultra -incremental -retime
compile_ultra -incremental -retime
compile_ultra -incremental -retime
compile_ultra -incremental -retime
compile_ultra -incremental -retime
set_critical_range 0.05 [current_design]
compile_ultra -incremental -retime
compile_ultra -incremental -retime
compile_ultra -incremental -retime
compile_ultra -incremental -retime
compile_ultra -incremental -retime
compile_ultra -incremental -retime
compile_ultra -incremental -retime
compile_ultra -incremental -retime
compile_ultra -incremental -retime
compile_ultra -incremental -retime
compile_ultra -incremental -area_high_effort_script
set_min_delay 0.55 -from [get_cells -of_objects [get_pins -of_objects [get_nets i_clk] -filter "lib_pin_name==CK"]] -to [get_cells -of_objects [all_fanout -flat -endpoints_only -from [get_pins -hierarchical */ECK]] -filter "is_sequential==true"]
compile -incremental_mapping -only_hold_time
reset_path -from [all_registers] -to [all_registers]
# UNC-PROBE: restore the TA SDC value before any report/write
# [course template lines removed]
### END MODIFIABLE ###

# [course template lines removed]

exit
