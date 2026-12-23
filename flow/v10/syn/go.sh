cd /var/tmp/v7/syn/v73_i12_2.30u0.40i0.35/02_SYN; export TMPDIR=/var/tmp/v7/syn/v73_i12_2.30u0.40i0.35/tmp SNPSLMD_QUEUE=true; mkdir -p $TMPDIR; source /path/to/tools/synthesis.sh cur >/dev/null 2>&1
s=$(date +%s); env  TAFORM='1' RETIME='0' UNC='0.40' MAXCORES='3' ICGE='0.35' NSRAM='32' BLKGRP='1' nice -n 5 dc_shell -f syn_v7.tcl > dc.log 2>&1; rc=$?
echo "rc $rc wall $(($(date +%s)-s))s host $(hostname -s) knobs: TAFORM='1' RETIME='0' UNC='0.40' MAXCORES='3' ICGE='0.35' NSRAM='32' BLKGRP='1' period 2.30" > DONE; bash summarize.sh > summary.txt 2>&1
