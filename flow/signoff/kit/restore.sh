#!/bin/bash
# O1 FINAL v23.1: restore tar DB on host4, STA @2.90 SI+A76, regenerate SDF/netlists, compare with tar.
set -eo pipefail
R=/var/tmp/o1final.qLqL; K=$R/kit; EV=$R/ev/restore
export SEALDIR=$R/extract/team055_final
mkdir -p "$EV"; cd $R; rm -rf restore; mkdir -p restore/out restore/tmp; cd restore
cp $K/{common,run,restore_a76}.tcl .
export STEP=restore_a76.tcl TMPDIR=$PWD/tmp TEMP=$PWD/tmp TMP=$PWD/tmp
source "$HOME/cvsd_final_apr/invenv.sh" >/dev/null 2>&1
trap 'rc=$?; echo $rc > "$EV/rc"; cp run.cmd run.out out/*.rpt out/*.groups out/*.options "$EV/" 2>/dev/null || :' EXIT
date; hostname
nice -n 5 timeout -k 300 1800 innovus -no_gui -overwrite -files run.tcl -log run >run.out 2>&1
grep -E '^A2 |^# Signoff Settings:|^\*\*ERROR' run.out
grep -q '^A2 DONE' run.out
if grep -q '^\*\*ERROR' run.out;then exit 2;fi
grep 'No violations found' out/placement.rpt
python3 -I $K/compare_sdf.py "$SEALDIR/05_POST/SCE_pr.sdf" out/SCE_pr.sdf
cmp <(grep -vE '^#  (OS:|Generated on:|Command:)' $SEALDIR/05_POST/SCE_pr.v) <(grep -vE '^#  (OS:|Generated on:|Command:)' out/SCE_pr.v) && echo "SCE_pr.v identical"
for f in SCE_postRoute{,_hold}.summary;do
 zcat "out/timingReports/$f.gz" > "$EV/$f"
 grep -E 'WNS|TNS|Violating Paths' "$EV/$f"
 diff <(grep -E 'WNS|TNS|Violating Paths' "$SEALDIR/04_APR/Report/$f") <(grep -E 'WNS|TNS|Violating Paths' "$EV/$f")
done
sha256sum out/SCE_pr.sdf out/SCE_pr.v out/SCE_pg.v out/geometry_final.def > $EV/out.sha256
echo 'PASS restored SDF, POST netlist, STA'; date
