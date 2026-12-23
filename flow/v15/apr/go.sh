cd /var/tmp/v7host6/u15D/exp/v80c_Uz_150f56; export TMPDIR=/var/tmp/v7host6/u15D/exp/v80c_Uz_150f56/tmp; rm -f RC; source /path/to/tools/innovus.sh cur >/dev/null 2>&1
export NET=netlist.v CPUS=8 FROM=finish P=1.56 ROWS=76,74 PX='287.76' YS='-0.25' CL='0' CTU='0' OUTINS='0.60' EARLY='icen_reg*:0.15 wcen_reg*:0.05 pcn_reg*:0.05 u_dp/wf8_reg*:0.12 u_dp/wg8_reg*:0.12 u_dp/v8_reg:0.12 u_dp/o8_reg_*:0.12 u_dp/h4_reg:0.12 u_dp/v4_reg:0.12 wq_reg*:-0.12 u_bt/q_reg*:-0.12 qr_reg_[1-9]__*:-0.05 qr_reg_1[0-9]__*:-0.05 qr_reg_2[0-2]__*:-0.05 u_dp/ok8_reg_*:0.12 inv_reg:0.12' DTGT='0' STS='0.035' CKKEEP='1' FAILSTOP='130' DUTYMODE='pair' PAIR='CLKINVX4 NOR2X4' PRESTS='0.060' PREIN='0.5' PREICG='-0.15' ICGW='5' SQADJ='-0.02' CTSSKEW='0.06' CCFULL='1' PRELATE='1' POKEEP='u_dp/FE_*drl5_[0-9]* u_dp/klq_reg_*' QCAP='0.055' QWEIGHT='6' FLIP1ST='1' LONGNET=0 MACMAP=macmap.txt PINROOM=85 PINROOM_HOT=85 FAILTNS='-3.0' LOOPS='2'
export BAND=0 BANDDENS=1 LOOPS=3
export M6W=3
export CLOSEMG=0 SDFMG=0 SWEEPLO=0.02
echo "$(date +%s) start finish of /var/tmp/v7layA/u15D/db/c2 P=1.56 OPTC=1.640 (default P+0.08) host $(hostname -s)" >> TIMES
nice -n 10 innovus -wait 240 -no_gui -overwrite -files apr_v7.tcl -log apr.log > apr.out 2>&1 < /dev/null; rc=$?
echo "$(date +%s) end rc $rc" >> TIMES; echo $rc > RC
