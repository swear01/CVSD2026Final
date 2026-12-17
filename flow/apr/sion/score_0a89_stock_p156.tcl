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
foreach {attr wanted} {period 1.560 setup_uncertainty 0.100} {
    foreach value [get_property [get_clocks i_clk] $attr] {
        if {abs($value-$wanted)>0.000001} {error "export $attr $value"}
    }
}
a1_mode score_save
saveDesign DBS/gate1540
write_sdf -max_view av_max -min_view av_min route.sdf
saveNetlist route.v -excludeCellInst {FILL1 FILL2 FILL4 FILL8 FILL16 FILL32 FILL64 ANTENNA}
g2per 1.560
# The stock G2 clock above selects av_max for setup and hold. Materialize the late graph first.
set w1_path [report_timing -late -from [all_registers] -to [all_registers] -max_paths 1 -collection]
set w1_cks [all_registers -clock_pins]
set w1_fd [open sinks.txt w]
set w1_missing 0
foreach_in_collection w1_ck $w1_cks {
    set w1_cell [get_cells -of_objects $w1_ck]
    set w1_rise [get_property $w1_ck arrival_max_rise]
    set w1_fall [get_property $w1_ck arrival_max_fall]
    if {$w1_rise eq ""} {set w1_rise NA}
    if {$w1_fall eq ""} {set w1_fall NA}
    if {![string is double -strict $w1_rise] || ![string is double -strict $w1_fall]} {incr w1_missing}
    puts $w1_fd "[get_object_name $w1_ck] [get_property $w1_cell ref_lib_cell_name] $w1_rise $w1_fall"
}
close $w1_fd
set w1_meta [open sinks.meta w]
puts $w1_meta "view av_max period 1.560 propagated i_clk units ns clock_pins [sizeof_collection $w1_cks] nonnumeric_rows $w1_missing"
close $w1_meta
if {![getDelayCalMode -SIAware -quiet]} {error "G2 SI disabled"}
if {![getExtractRCMode -coupled -quiet]} {error "uncoupled G2"}
puts "A1_SI_ON G2"
a1_mode G2
line W2_G2
source $::env(HOME)/.local/state/r1540x/w4-exec/wall_rc.tcl
w2_wall_rc routed_rc.tsv
dump rows.txt
set bits {160 162 168 169 170 172 184 185 187 188 0 28 30 31}
set sf [open wall.tsv w]
foreach n $bits {
    set bus [expr {$n<32 ? "PTR" : "IMG"}]
    set pinbit [expr {$n%8}]
    if {[info exists ::env(W2_BANK23)] && $::env(W2_BANK23) && $n>=184} {
        set pinbit [lindex {6 4 2 5 7 0 1 3} $pinbit]
    }
    set qname [format {G_%s_%d__u_%s/Q[%d]} $bus [expr {$n/8}] [string tolower $bus] $pinbit]
    set pin [get_pins -quiet $qname]
    if {[sizeof_collection $pin]!=1} {error "missing $qname"}
    foreach edge {rise fall} {
        set p [report_timing -late -${edge}_through $pin -max_paths 1 -collection]
        if {[sizeof_collection $p]!=1} {error "missing $edge path through $qname"}
        puts $sf "$bus $n $edge [get_property $p slack] [gp $p launching_point] [gp $p capturing_point]"
    }
}
foreach bit {0 1 2 3 4 5 6 7} {
    set wp [get_pins [format {G_IMG_23__u_img/D[%d]} $bit]]
    set ws [get_property [report_timing -late -to $wp -max_paths 1 -collection] slack]
    set wh {}
    foreach vv {av_max av_min} {
        set_analysis_view -setup {av_max} -hold [list $vv]
        lappend wh [get_property [report_timing -early -to $wp -max_paths 1 -collection] slack]
    }
    puts $sf "WRITE IMG23 $bit setup $ws hold $wh"
    set_analysis_view -setup {av_max} -hold {av_max}
}
close $sf
report_timing -late -from [all_registers] -to [all_registers] -max_paths 45 -nworst 1 -path_type full_clock > worst.rpt
source $::env(HOME)/.local/state/r1540x/w4-exec/kit/walls.tcl
verify W2_G2
report_timing -late -to [get_pins -of [get_cells -hier -filter "ref_name=~TLATNCA*"] -filter "name==E"] -max_paths 10 -nworst 1 -unique_pins -path_type full_clock > icgE.rpt
if {[catch {
 source $::env(SIHOME)/si_points.tcl
 a1si_export original
 if {![getSIMode -separate_delta_delay_on_data -quiet]} {
    setSIMode -separate_delta_delay_on_data true
    extractRC
    a1si_export separated
 }
} err]} {puts "A1_DIAG_ERROR $err $::errorInfo"}
puts "W2_SCORE_DONE"
exit
