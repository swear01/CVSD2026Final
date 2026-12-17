#!/bin/bash
set -euo pipefail
e=/home/user/.local/state/r1540x/w1-exec/dbt100
variant=$1
density=$2
name=${variant}_${density#0.}${SFX:?}
export DS=$e/ds
export W2_BANK23=0
export SCREEN=0 SDCPER=${CYC:?} QCAP=$e/$variant/qcap.tcl PRESTS=0.05 PLACEONLY=1 XKV='OUTINS=0.50 GRP=1 GW=5 CPUS=4'
mkdir -p "$DS"
test ! -e "$DS/$name" && test ! -e "$DS/${name}_aims35" || exit 9
nice -n 10 bash "$SIHOME/place_g3p.sh" "$name" "$density" ${NLR:?} ${NUR:?} NONE "$e/$variant/reclaim.v" $CYC > "$DS/$name.log" 2>&1
grep -qx PLACED "$DS/$name/done"
export GRP=1 GW=5 STS_X=0.035 AIM=1 AIM_W=3 AIM_SADJ=-0.020 SKEW=0.06
nice -n 10 bash "$SIHOME/route_g3p.sh" "${name}_aims35" "$name" K 0.50 > "$DS/${name}_aims35.log" 2>&1
cat "$DS/${name}_aims35/done"
