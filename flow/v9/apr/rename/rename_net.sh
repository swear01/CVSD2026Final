#!/bin/bash
# rename_net.sh <tag> <newtag> <hierarchical net> <new hierarchical name> : 1. restore DBS/final, rename one net, save as new database; 2. fresh restore of it, every export and report of finish.tcl again. <tag> is only read.
t=$1 n=$2 net=$3 new=$4; D=/var/tmp/v7/apr/$t; N=/var/tmp/v7/apr/$n; [ -e $N ] && { echo "$N exists"; exit 1; }; date
mkdir $N; rsync -a --exclude 'DBS/pass*' --exclude 'DBS/pr*' --exclude tmp --exclude 'gds.*' --exclude RC --exclude out/SCE.gds $D/ $N/; cd $N; mkdir -p tmp rename; export TMPDIR=$N/tmp
rm -rf DBS; mkdir DBS out_new; rm -rf rename/src; mkdir rename/src; cp -rL $D/DBS/final.dat rename/src/; cp $D/DBS/final rename/src/
cat > rename/1.tcl <<T
restoreDesign rename/src/final.dat SCE; setMultiCpuUsage -localCpu 2
set o [get_nets {$net}]; puts "V7R before [sizeof_collection \$o] [get_object_name \$o]"
set p [dbGet top.nets.name {$net} -p]; puts "V7R db before [llength \$p] wires [llength [dbGet \$p.wires]] vias [llength [dbGet \$p.vias]] terms [dbGet \$p.instTerms.name]"
foreach {k c} [list \
 name [list rename_obj {$net} {${new##*/}}] full [list rename_obj {$net} {$new}] \
 hnet {rename_obj [get_db hnets {$net}] {${new##*/}}} \
 map [list update_names -net -change_modules {${net%/*}} -map [list [list {${net##*/}} {${new##*/}}]] -log_file rename/update_names.txt] \
 mapall [list update_names -net -map [list [list {${net##*/}} {${new##*/}}]] -log_file rename/update_names.txt] ] {
  if {[catch \$c r]} { set r "error \$r" }; puts "V7R try \$k: \$c -> [string range \$r 0 300]"
  if {[dbGet top.nets.name {$new}] eq {$new}} { puts "V7R renamed by \$k"; break } }
set q [dbGet top.nets.name {$new} -p]; puts "V7R db after old [dbGet top.nets.name {$net}] new [dbGet \$q.name] wires [llength [dbGet \$q.wires]] vias [llength [dbGet \$q.vias]] terms [dbGet \$q.instTerms.name]"
if {[dbGet \$q.name] ne {$new}} { puts "V7R FAIL rename"; exit 1 }
saveDesign DBS/final
puts "V7R SAVED"
exit
T
cat > rename/2.tcl <<'T'
restoreDesign DBS/final.dat SCE; setMultiCpuUsage -localCpu 2
report_path_groups > out/path_groups.rpt
puts "V7R TARGETSLACK setup [getOptMode -setupTargetSlack -quiet] hold [getOptMode -holdTargetSlack -quiet]"
puts "V7R CLOCK period [get_property [get_clocks i_clk] period] unc [get_property [get_clocks i_clk] setup_uncertainty]"
setExtractRCMode -engine postRoute -coupled true
extractRC
timeDesign -postRoute -prefix SCE_postRoute -outDir out/timingReports
timeDesign -postRoute -hold -prefix SCE_postRoute -outDir out/timingReports
report_min_pulse_width -violation_only > out/min_pulse_width.rpt
report_constraint -all_violators -check_type {pulse_width clock_period} > out/clock_checks.rpt
summaryReport -noHtml -outfile out/summaryReport.rpt
clearDrc; verify_drc -limit 1000 -report out/SCE.geom.rpt
clearDrc; verifyConnectivity -type all -error 1000 -warning 1000 -report out/SCE.conn.rpt
clearDrc; verifyProcessAntenna -report out/SCE.antenna.rpt -error 1000
clearDrc; checkPlace out/checkplace.rpt
saveNetlist out/SCE_pr.v -excludeCellInst {FILL64 FILL32 FILL16 FILL8 FILL4 FILL2 FILL1 ANTENNA}
saveNetlist out/SCE_pg.v -phys -excludeLeafCell -exportTopPGNets
defOut -floorplan -netlist -routing out/geometry_final.def
write_sdf -max_view av_max -min_view av_min out/SCE_pr.sdf
streamOut out/SCE.gds -mapFile library/streamOut.map -libName DesignLib -merge {library/gds/tsmc13gfsg_fram.gds sram_1024x8_t13/sram_1024x8_t13.gds} -units 1000 -mode ALL
puts "V7R DONE"
exit
T
set --; source /path/to/tools/innovus.sh cur >/dev/null 2>&1
nice -n 10 innovus -wait 240 -no_gui -files rename/1.tcl -log rename/1.log > rename/1.out 2>&1 </dev/null; grep -E '^V7R|ERROR' rename/1.out | cut -c1-400; grep -q '^V7R SAVED' rename/1.out || { echo RENAME_FAILED; exit 1; }
rm -rf rename/src; date; rmdir out_new
nice -n 10 innovus -wait 240 -no_gui -files rename/2.tcl -log rename/2.log > rename/2.out 2>&1 </dev/null; grep -E '^V7R|ERROR' rename/2.out | cut -c1-300; grep -q '^V7R DONE' rename/2.out || { echo RENAME_FAILED step 2; exit 1; }
echo ENDRENAME; date
