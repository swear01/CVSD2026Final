proc fail {message code} {
    puts stderr "SCE290_FAIL: $message"
    exit $code
}

source part.tcl
file mkdir work
# [course template lines removed]
set_host_options -max_cores $::env(CORES)
set search_path [concat [list .] $search_path]
set target_library [list $::env(STD_DB) $::env(SRAM_1K_DB) $::env(SRAM_8K_DB)]
set link_library [concat [list *] $target_library [list dw_foundation.sldb]]
# [course template lines removed]
set hdlin_translate_off_skip_text TRUE
# [course template lines removed]
set stub_modules {}
foreach edge $boundary_instances {
    lappend stub_modules [lindex $edge 1]
}
if {[llength $stub_modules]} {
    set_app_var hdlin_elaborate_black_box $stub_modules
}
if {![analyze -format sverilog design.sv]} { fail "analysis failed" 3 }
if {$root_parameters eq ""} {
    if {![elaborate $root_module]} { fail "elaboration failed" 4 }
} else {
    if {![elaborate $root_module -parameters $root_parameters]} { fail "elaboration failed" 4 }
}
set root_design [get_designs -quiet "${root_module}*"]
if {[sizeof_collection $root_design] != 1} { fail "expected one parameterized root design" 4 }
current_design $root_design
if {![link]} { fail "link failed" 5 }
set enable_recovery_removal_arcs true
# [course template lines removed]
set selected_clock [get_clocks i_clk]
if {[sizeof_collection $selected_clock] != 1 || abs([get_attribute $selected_clock period] - 1.780) > 0.0000001} {
    fail "wrong clock period" 6
}
proc check_boundaries {edges check_area} {
    foreach edge $edges {
        lassign $edge instance reference
        set cell [get_cells -quiet $instance]
        if {[sizeof_collection $cell] != 1 || ![string match "${reference}*" [get_attribute $cell ref_name]]} {
            fail "wrong child $instance of $reference" 7
        }
        set pin_count [sizeof_collection [get_pins -quiet -of_objects $cell]]
        if {$pin_count == 0} { fail "zero-pin stub $instance" 7 }
        if {$check_area} {
            set area [get_attribute $cell area -quiet]
            if {$area ne "" && $area != 0.0} { fail "nonzero stub area $instance = $area" 7 }
            puts "SCE290_BOUNDARY $instance $reference pins=$pin_count area=${area}"
        } else {
            set_dont_touch $cell
        }
    }
}
proc check_leaves {expected_part} {
    set sram_count [sizeof_collection [get_cells -quiet -hierarchical -filter {ref_name == sram_1024x8_t13}]]
    set lookahead_count [sizeof_collection [get_cells -quiet -hierarchical -filter {ref_name =~ sce255_g4_lookahead*}]]
    if {$sram_count != ($expected_part eq "banks" ? 24 : 0)} { fail "SRAM count $sram_count for $expected_part" 8 }
    if {$lookahead_count != ($expected_part eq "g4" ? 2 : 0)} { fail "lookahead count $lookahead_count for $expected_part" 8 }
    puts "SCE290_LEAVES part=$expected_part sram=$sram_count lookahead=$lookahead_count"
}
check_boundaries $boundary_instances 0
check_leaves $expected_part
set compile_enable_register_merging false
# [course template lines removed]
set_dont_use [get_lib_cells slow/TLATNTSCA*]
set_clock_gating_style -sequential_cell latch -positive_edge_logic integrated -control_point none -max_fanout 16 -minimum_bitwidth 3
if {![compile -map_effort low -area_effort low -gate_clock]} { fail "standard compile failed" 9 }

check_boundaries $boundary_instances 1
check_leaves $expected_part
report_area -hierarchy -nosplit > area.rpt
report_reference -hierarchy -nosplit > references.rpt
puts "SCE290_MAPPED $expected_part [get_object_name $root_design] $root_parameters"
exit
