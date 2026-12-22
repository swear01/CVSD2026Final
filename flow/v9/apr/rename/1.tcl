restoreDesign rename/src/final.dat SCE; setMultiCpuUsage -localCpu 2
set o [get_nets {u_dp/N4182}]; puts "V7R before [sizeof_collection $o] [get_object_name $o]"
set p [dbGet top.nets.name {u_dp/N4182} -p]; puts "V7R db before [llength $p] wires [llength [dbGet $p.wires]] vias [llength [dbGet $p.vias]] terms [dbGet $p.instTerms.name]"
foreach {k c} [list  name [list rename_obj {u_dp/N4182} {N4182_u}] full [list rename_obj {u_dp/N4182} {u_dp/N4182_u}]  hnet {rename_obj [get_db hnets {u_dp/N4182}] {N4182_u}}  map [list update_names -net -change_modules {u_dp} -map [list [list {N4182} {N4182_u}]] -log_file rename/update_names.txt]  mapall [list update_names -net -map [list [list {N4182} {N4182_u}]] -log_file rename/update_names.txt] ] {
  if {[catch $c r]} { set r "error $r" }; puts "V7R try $k: $c -> [string range $r 0 300]"
  if {[dbGet top.nets.name {u_dp/N4182_u}] eq {u_dp/N4182_u}} { puts "V7R renamed by $k"; break } }
set q [dbGet top.nets.name {u_dp/N4182_u} -p]; puts "V7R db after old [dbGet top.nets.name {u_dp/N4182}] new [dbGet $q.name] wires [llength [dbGet $q.wires]] vias [llength [dbGet $q.vias]] terms [dbGet $q.instTerms.name]"
if {[dbGet $q.name] ne {u_dp/N4182_u}} { puts "V7R FAIL rename"; exit 1 }
saveDesign DBS/final
puts "V7R SAVED"
exit
