#!/bin/bash
# usage: run.sh DB(pr_trim path without .dat) TAG   (on the DB host)
set -eo pipefail
here=/home/user/.agent-worktrees/cvsd-final-sce-main/exp/o2/rows; o3=/home/user/.agent-worktrees/cvsd-final-sce-main/exp/o3/sta1580
export O3TCL=$here/census.tcl W2_DB=$(realpath "$1") SIHOME=/home/user/.agent-worktrees/cvsd-final-sce-main/exp/o3/a14cdraw/sion ARM=a76 OUT=$here/runs/$2 PERS="1.600 1.580"
test -e "$W2_DB.dat"
d=$(mktemp -d /var/tmp/o3_sta1580_$2.XXXX); cd "$d"; mkdir tmp; export TMPDIR=$d/tmp
source "$HOME/cvsd_final_apr/invenv.sh" >/dev/null 2>&1 || true
nice -n 10 timeout -k 300 3000 innovus -no_gui -overwrite -files $o3/wrap.tcl -log sta > sta.out 2>&1 </dev/null || true
grep -i 'Signoff Settings: SI' sta.out | head -2; grep '^O2CENSUS' sta.out | tee $here/runs/$2.census
