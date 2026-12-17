proc a1_mode {stage} {
    set setup [getSIMode -setup_slack -quiet]
    set hold [getSIMode -hold_slack -quiet]
    set aware [getDelayCalMode -SIAware -quiet]
    puts "A1_A76 $stage aware=$aware setup=$setup hold=$hold"
    if {!$aware || $setup != 3.0 || $hold != 3.0} {error "A76 mismatch $stage"}
}
proc a1_enable {stage} {
    setDelayCalMode -SIAware true
    setSIMode -setup_slack 3.0 -hold_slack 3.0
    a1_mode $stage
}
