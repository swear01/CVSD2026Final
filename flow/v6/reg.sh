#!/bin/bash
# reg.sh TAG : (on the DC host) register /var/tmp/v5/dc/TAG netlist as ocfq/v5TAG, reclaim it, add the QCAP guides -> dbt100/oc_v4TAG_qf
set -eo pipefail
t=$1; n=v5$t; D=${2:-/var/tmp/v5/dc}/$t; O=$HOME/.local/state/r1540x/w1-exec/ocfq/$n; K=$HOME/.agent-worktrees/cvsd-final-sce-main/exp/o3/c96kit
mkdir "$O"; cp $D/01_RTL/SCE.v $D/02_SYN/syn.tcl $D/02_SYN/SCE_dc.sdc $D/02_SYN/Netlist/SCE_syn.{v,sdf} $D/02_SYN/Report/SCE_syn.{area,timing_max,timing_min} "$O/"
cp "$O/SCE_syn.v" "$O/mapped.v"; (cd "$O"; sha256sum SCE.v > SCE.sha256; echo 0 > dc.exit)
python3 -I "$HOME/cvsd_final_apr/a3-kit/sim/xnx_audit.py" "$O/mapped.v" > "$O/dc.xnx"
cd /var/tmp/v5; bash $K/rc.sh $n $O/SCE_syn.v; bash $K/qf.sh $n $n
