cd /var/tmp/v7/apr/v71i_70; export TMPDIR=/var/tmp/v7/apr/v71i_70/tmp; mkdir -p tmp out DBS; rm -f RC
source /path/to/tools/innovus.sh cur >/dev/null 2>&1
export NET=netlist.v CPUS=8 FROM=fp P=1.6 ROWS=70,70 OUTINS='0.60' EARLY='icen_reg*:0.15 wq_reg*:-0.10 u_bt/q_reg*:-0.08 qr_reg_[1-9]__*:-0.05 qr_reg_1[0-9]__*:-0.05 qr_reg_2[0-2]__*:-0.05' STS='0.035' PRESTS='0.05' PREIN='0.5' PREICG='-0.15' ICGW='5' SQADJ='-0.02' CTSSKEW='0.06' PRELATE='1' LOOPS='2'
echo "$(date +%s) start $FROM ROWS=70,70 OUTINS='0.60' EARLY='icen_reg*:0.15 wq_reg*:-0.10 u_bt/q_reg*:-0.08 qr_reg_[1-9]__*:-0.05 qr_reg_1[0-9]__*:-0.05 qr_reg_2[0-2]__*:-0.05' STS='0.035' PRESTS='0.05' PREIN='0.5' PREICG='-0.15' ICGW='5' SQADJ='-0.02' CTSSKEW='0.06' PRELATE='1' LOOPS='2' P=1.6 OPTC=1.680 host $(hostname -s)" >> TIMES
nice -n 5 innovus -no_gui -overwrite -files apr_v7.tcl -log apr.log > apr.out 2>&1 < /dev/null; rc=$?
echo "$(date +%s) end rc $rc" >> TIMES; echo $rc > RC
