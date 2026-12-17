if {[catch {source $::env(STEP)} problem]} {puts stderr "A2 ERROR $::errorInfo";exit 1}
exit
