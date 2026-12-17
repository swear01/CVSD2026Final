#!/bin/bash
# O3 12/17 (MAIN): a14c 97r draw with CTS leaf transition knob (CTSLT, default 0.15), kit = O3 a14cdraw/sion (MINLOW cull on).
# Screen = O2 f7bc92fa rules: r2r >= -0.060, low@1.600 = G2+0.020 >= 890, icgE/tbout + 0.040 >= 0. PASS -> O2 ta_r.sh + census (1.600, 1.580).
# usage: draw_lt.sh SEED NL NU   (on host3/host4/host2)
set -euo pipefail
here=/home/user/.agent-worktrees/cvsd-final-sce-main/exp/o3/rows; o2=/home/user/.agent-worktrees/cvsd-final-sce-main/exp/o2/rows
s=$1; nl=$2; nu=$3; r=$((nl+nu)); export CTSLT=${CTSLT:-0.15}
case $((nl%2)) in 0);; *) echo "odd NL" >&2; exit 2;; esac
case "$(hostname -s)" in host2|host4|host3);; *) exit 1;; esac
if [[ $(hostname -s) == host3 ]]; then awk '$1>=40{exit 1}' /proc/loadavg; fi
export SIHOME=/home/user/.agent-worktrees/cvsd-final-sce-main/exp/o3/a14cdraw/sion ARM=a76
t=r$r; [ "$nl" = 50 ] || t=${t}n$nl; sfx=c168si76$t; tag=${s}${t}lt${CTSLT#0.}
cd "$HOME/.local/state/r1540x/w1-exec/dbt100"
echo "O3 LT start $tag CTSLT=$CTSLT $(date +%T)"
CYC=1.68 SFX=$sfx NLR=$nl NUR=$nu timeout -k 60s 18000s bash "$SIHOME/seed.sh" a3a14cv_qf "$s" || true
d=ds/oc_a3a14cv_qf_${s}${sfx}_aims35
st=$(cat "$d/done" 2>/dev/null || echo NONE)
if [ "$st" != ROUTED ]; then echo "O3 LT $tag done=$st cull=$(cat $d/low_cull 2>/dev/null)" | tee "$here/runs/$tag.screen"; exit 0; fi
grep -h 'SCE334 CTSV\|SCE334 PULSE\|target_max_trans' "$(cat $d/location)"/cts_run.out | head -12 > "$here/runs/$tag.cts" || true
g=$(grep '^E W2_G2 @' "$d/raw/g2.txt" | head -1); echo "$g" > "$here/runs/$tag.g2"
v() { awk -v k=$1 '{for(i=1;i<=NF;i++) if($i==k) print $(i+1)}' <<<"$g"; }
r2r=$(v r2r); low=$(v low); icg=$(v icgE); tb=$(v tbout); low1600=$(python3 -c "print(round(($low+0.020)*1000))")
pass=NO; python3 -c "import sys; sys.exit(0 if float('$r2r')>=-0.060 and $low1600>=890 and float('$icg')+0.040>=0 and float('$tb')+0.040>=0 else 1)" && pass=YES
echo "O3 ROWS $tag r2r $r2r low@1.600 $low1600 icgE $icg tbout $tb pass $pass db $(hostname -s):$(sed -n 2p "$d/raw_handoff/host_db_inputs.txt")" | tee "$here/runs/$tag.screen"
[ $pass = YES ] || exit 0
TSUF=lt${CTSLT#0.} bash $o2/ta_r.sh $s $r
bash $o2/census.sh "$(cat /home/user/.agent-worktrees/cvsd-final-sce-main/exp/o3/shipv20/runs/ona14c${s}r${r}lt${CTSLT#0.}/work)/pkg/final" $tag
echo "O3 LT $tag TA+census done $(date +%T)"
