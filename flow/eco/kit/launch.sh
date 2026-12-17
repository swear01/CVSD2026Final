#!/bin/bash
# O3 8690 data-ECO round: launch.sh ROUND BASEWORK   (host2). eco in ROUND/eco.tcl
set -eo pipefail
cd "$(dirname "$0")"
test "$(hostname -s)" = host2
o=$PWD/${1:?}; base=${2:?}
e=$(realpath ../shipv20)
test -s "$o/eco.tcl"; test ! -e "$o/work"
w=$(mktemp -d /tmp/o3e8690_${1}.XXXXXXXX); echo "$w" >"$o/work"; echo "$base" > "$o/base"
cp "$e/"{physical,pincheck,route,qn3,common,a76}.tcl "$e/SCE_apr.sdc" "$o/eco.tcl" export.tcl size.tcl swap.tcl apply.tcl items.tsv wide.tsv "$w/"
cd "$w"; mkdir -p out DBS tmp pkg/chk pkg/rpt/timingReports
cp -a "$base/pkg/final.dat" DBS/src.dat
cp "$base/out/geometry_final.def" out/geometry_base.def
cp "$base/pkg/chk/SCE_pr.v" out/raw.v
ln -s "$HOME/cvsd_final_apr/b2/"{library,sram_1024x8_t13} .
source "$HOME/cvsd_final_apr/invenv.sh" >/dev/null 2>&1
export TMPDIR=$w/tmp TEMP=$w/tmp TMP=$w/tmp
trap 'cp run.out out/*.rpt out/*.tsv "$o/" 2>/dev/null || true' EXIT
exec 9>/tmp/a1ship_claim_host2.lock; flock -x 9
/usr/bin/python3 -I "$e/capacity.py"
flock -u 9
bash "$HOME/.local/state/r1540x/w1-exec/ocfq/unionkit/w3_tool.sh" nice -n 5 timeout 5400 innovus -no_gui -overwrite -files export.tcl -log run >run.out 2>&1 || { tail -24 run.out;exit 1; }
grep -Fxq O3_TA_DONE run.out
grep -E '^A1|^A2 SI|^E FINAL|^O3|Signoff Settings:' run.out >"$o/settings.txt"
cp pkg/rpt/timingReports/*summary.gz "$o/"
sha256sum pkg/chk/* > "$o/written.sha256"
/usr/bin/python3 -I "$e/sta.py" "$o" "$o/sta.json"
O3_ALLOW_MASTER="$(cat "$o/allow_master" 2>/dev/null)" /usr/bin/python3 -I "$OLDPWD/clock.py" final | tee "$o/clock.log" || true
python3 /home/user/.agent-worktrees/cvsd-final-sce-main/exp/o3/w8690ta/pindiff.py out/raw.v pkg/chk/SCE_pr.v > "$o/pindiff.txt"
python3 -I "$e/audit_outputs.py" --strict --summary pkg/chk/SCE_pr.v > "$o/qn.log" 2>&1 || true
grep -q '"met": true' "$o/sta.json" && test "$(grep -c 'differences 0' "$o/clock.log")" = 4 && grep -Fxq 'E FINAL VERIFY antenna 0 place 0 drc 0 conn 0' "$o/settings.txt" || { echo "O3 GATE FAIL (sta/clock/verify)"; exit 3; }
# sims 4x @1.600 W160 golden
mkdir -p "$o/sim"; cd "$e/sim"
for p in 0 2 5 7; do bash sweep.sh $p 1600 "$w" p1600 "$o/sim" w160 > "$o/sim/p1600_pat$p.log" 2>&1 & done
wait
for p in 0 2 5 7; do python3 -c "import json;d=json.load(open('$o/sim/p1600/pat$p/summary.json'));print('PAT$p',d['functional'],d['cycles'],d['golden'],'tchk',d['after10'],d['first_endpoint'],d.get('known_reads'))"; done | tee "$o/simsum.txt"
