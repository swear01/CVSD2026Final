#!/bin/bash
set -eo pipefail
cd "$(dirname "$0")"
export ARM=$1
o=$PWD/runs/$1$2; w=$(cat "$o/work")
cp *.tcl audit_outputs.py plan.py SCE_apr.sdc "$w/"
cd "$w"
mkdir -p tmp out pkg/chk pkg/rpt/timingReports
ln -s "$HOME/cvsd_final_apr/b2/"{library,sram_1024x8_t13} .
source "$HOME/cvsd_final_apr/invenv.sh" >/dev/null 2>&1
export TMPDIR=$w/tmp TEMP=$w/tmp TMP=$w/tmp STEP=gate.tcl
trap 'cp run.out run.cmd out/*.rpt out/*.options out/*.groups "$o/" 2>/dev/null || true' EXIT
if [[ $(hostname -s) = host2 ]];then /usr/bin/python3 -I "$o/../../capacity.py";fi
/usr/bin/python3 -I "$o/../../headroom.py"
bash "$HOME/.local/state/r1540x/w1-exec/ocfq/unionkit/w3_tool.sh" nice -n 5 timeout -k 300 2400 innovus -no_gui -overwrite -files run.tcl -log run >run.out 2>&1 || { tail -24 run.out;exit 1; }
grep -Fxq A1_TA_DONE run.out
grep -E '^A1|^A2 SI|^A2 GROUPS|^E FINAL|Signoff Settings:' run.out >"$o/settings.txt"
cp pkg/rpt/timingReports/*summary.gz "$o/"
sha256sum pkg/chk/* > "$o/written.sha256"
python3 -I "$o/../../sta.py" "$o" "$o/sta.json"
