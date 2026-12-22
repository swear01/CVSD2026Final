#!/bin/bash
# sign.sh DBDIR TAG CKBASE_DEF ["prior run.outs"] ["allowed flop masters"] : sign-off kit (ICV DRC/LVS, preflight, Q25, clock audit, Formality vs v4 DC netlist + v5 RTL change (v5ref2.v))
DB=$1; t=$2; ckb=$3; ro=$4; am=$5; R=$HOME/.agent-worktrees/cvsd-final-sce-main/exp/v232/e3sign; EV=$R/ev_v6_$t; mkdir -p $EV /var/tmp/v5/sign; cd /var/tmp/v5/sign
N=${REF:-/var/tmp/v5/lec/v5ref2.v}
( CK_BASE=$ckb CK_RUNOUTS="$ro" O3_ALLOW_MASTER="${am:- }" timeout 2400 bash $R/phy_rerun.sh $DB $EV/phy > phy_$t.out 2>&1; echo "phy rc $?" >> phy_$t.out ) &
( timeout 2400 bash $R/lec/run.sh $DB $EV/lec $N > lec_$t.out 2>&1; echo "lec rc $?" >> lec_$t.out ) & wait
echo "=== $t PHY"; sed -n '/== SUMMARY/,$p' phy_$t.out; tail -2 phy_$t.out; echo "=== LEC"; tail -12 lec_$t.out
