#!/bin/bash
# sign.sh DBDIR TAG CKBASE_DEF ["prior run.outs"] ["allowed flop masters"] : v3 sign-off kit (ICV DRC/LVS, preflight, Q25, clock audit, Formality vs v4 DC netlist)
DB=$1; t=$2; ckb=$3; ro=$4; am=$5; R=$HOME/.agent-worktrees/cvsd-final-sce-main/exp/v232/e3sign; EV=$R/ev_v4_$t; mkdir -p $EV /var/tmp/v4/sign; cd /var/tmp/v4/sign
N=${REF:-$HOME/.local/state/r1540x/w1-exec/ocfq/v4bu31c35/SCE_syn.v}
( CK_BASE=$ckb CK_RUNOUTS="$ro" O3_ALLOW_MASTER="${am:- }" timeout 2400 bash $R/phy_rerun.sh $DB $EV/phy > phy_$t.out 2>&1; echo "phy rc $?" >> phy_$t.out ) &
( timeout 2400 bash $R/lec/run.sh $DB $EV/lec $N > lec_$t.out 2>&1; echo "lec rc $?" >> lec_$t.out ) & wait
echo "=== $t PHY"; sed -n '/== SUMMARY/,$p' phy_$t.out; tail -2 phy_$t.out; echo "=== LEC"; tail -12 lec_$t.out
