"""Only run in the new draw copy, immediately before the route process."""
from pathlib import Path
def edit(name,old,new):
 p=Path(name)
 s=p.read_text()
 assert s.count(old)==1,(p,old,s.count(old))
 p.write_text(s.replace(old,new))
edit('ENV.txt','PROSI=0','PROSI=1')
edit('flow.tcl','-routeWithSiDriven [expr {$TDR ? true : false}]','-routeWithSiDriven true')
edit('flow.tcl','stage route\nsetNanoRouteMode','stage route\nsetDelayCalMode -SIAware true\nsetNanoRouteMode')
edit('flow.tcl','''# SCE363 PROSI=0 (MAIN 12/02 OK): post-route opt with SI-aware delay calc off = signoff basis (SDFSI=0, G2 SIOFF)
if {![envd PROSI 1]} { setDelayCalMode -SIAware false; puts "SCE363 PROSI off" }''','''if {![envd PROSI 0]} {error "expected PROSI=1"}
setDelayCalMode -SIAware true
if {![getDelayCalMode -SIAware -quiet]} {error "postRoute SI disabled"}
puts "A1_SI_ON postRoute"''')
edit('flow.tcl','freeDesign; restoreDesign DBS/pr_best.dat SCE','freeDesign; restoreDesign DBS/pr_best.dat SCE\n  setDelayCalMode -SIAware true')
edit('apply3.tcl','setDelayCalMode -SIAware false','setDelayCalMode -SIAware true')
edit('flow.tcl','saveDesign DBS/route\n','source $::env(SIHOME)/a76.tcl\na1_enable route_save\nsaveDesign DBS/route\n')
edit('flow.tcl','puts "A1_SI_ON postRoute"','a1_enable postRoute\nputs "A1_SI_ON postRoute"')
edit('flow.tcl','restoreDesign DBS/pr_best.dat SCE\n  setDelayCalMode -SIAware true','restoreDesign DBS/pr_best.dat SCE\n  a1_enable pr_best')
edit('flow.tcl','saveDesign DBS/pr\n','a1_mode pr_save\nsaveDesign DBS/pr\n')
edit('apply3.tcl','  setDelayCalMode -SIAware true','  source $::env(SIHOME)/a76.tcl\n  a1_enable trim')
edit('apply3.tcl','  saveDesign DBS/pr_trim','  a1_mode trim_save\n  saveDesign DBS/pr_trim')
