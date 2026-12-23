#!/bin/bash
# probe.sh <host> <period> <tag> file... ; result in /var/tmp/v7/probe/<tag> on host
h=$1; p=$2; t=$3; shift 3; here=$(cd "$(dirname "$0")" && pwd); W=/var/tmp/v7/probe/$t; s=$(mktemp -d)
cat "$@" > $s/SCE.v; echo '`include "SCE.v"' > $s/flist.sv; sed -E "s/^(set CYCLE +)[0-9.]+/\1$p/" $here/SCE_dc.sdc > $s/SCE_dc.sdc; cp ${PT:-$here/probe.tcl} $s/probe.tcl
ssh -o BatchMode=yes $h "rm -rf $W; mkdir -p $W; ln -s $here/../../sram_1024x8_t13 /var/tmp/v7/probe/sram 2>/dev/null; true"; rsync -a $s/ $h:$W/
ssh -o BatchMode=yes $h "cd $W; ln -sfn $here/../../sram_1024x8_t13 ../sram; source /path/to/tools/synthesis.sh cur >/dev/null 2>&1; ${KV:-} dc_shell -f probe.tcl > dc.log 2>&1; grep -E 'Combinational Area|Noncomb|Design +WNS|Total Neg|Macro' qor.rpt | head -8; awk '\$1!~/clk_gate/ && NF>=6' area.rpt | sed -n '/^SCE /,\$p' | sort -k2 -gr | head -${N:-14}" 2>/dev/null
ssh $h "cat $W/ends.rpt" 2>/dev/null | python3 -c '
import sys,re
from collections import defaultdict
d=defaultdict(lambda:[0,9.0])
for l in sys.stdin:
    m=re.match(r"\s*(\S+)\s+\(.*?\)\s+.*?(-\d+\.\d+)\s*$",l)
    if m:
        k=re.sub(r"\d+(?=\]|_|/|$)","#",m.group(1));d[k][0]+=1;d[k][1]=min(d[k][1],float(m.group(2)))
for k,v in sorted(d.items(),key=lambda x:x[1][1])[:45]: print(f"{v[1]:7.2f} {v[0]:4d} {k}")'
