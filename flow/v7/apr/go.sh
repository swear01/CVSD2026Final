cd /var/tmp/v7/apr/v71p_70; export TMPDIR=/var/tmp/v7/apr/v71p_70/tmp; mkdir -p tmp out DBS; rm -f RC
source /path/to/tools/innovus.sh cur >/dev/null 2>&1
export NET=netlist.v CPUS=6 FROM=ctsopt P=1.74 ROWS=70,70 STS='0.035' DUTYMODE='none' ICGW='5' SQADJ='-0.02' LOOPS='2'
echo "$(date +%s) start $FROM ROWS=70,70 STS='0.035' DUTYMODE='none' ICGW='5' SQADJ='-0.02' LOOPS='2' P=1.74 OPTC=1.820 host $(hostname -s)" >> TIMES
nice -n 5 innovus -wait 240 -no_gui -overwrite -files apr_v7.tcl -log apr.log > apr.out 2>&1 < /dev/null; rc=$?
echo "$(date +%s) end rc $rc" >> TIMES; echo $rc > RC
