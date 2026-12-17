#!/bin/bash
# O2 12/17 (MAIN): 8650-lt15 97r route-in-loop ECO (eco8) on host2. usage: launch_eco_r8.sh ROUND BASEWORK   env: ECO (eco8.tcl) O2PER (1.600) O2CAP (30)
# Gate (MAIN 12/17 sim-driven, v22.1 sealed at guide -0.015): guide r2r >= O2SIMR2R (-0.015), sramin/icgE/tbout >= 0, low >= 0.890 (MAIN final; ECO keep walls stay +0.010). STA@2.90 met, clock 4x diff 0, VERIFY 0, guide 1.600 r2r/sramin >=0 -> 4 sims @1.600 (or SIMPER) + ICV DRC/LVS (shipv20/phy/check.sh).
set -eo pipefail
E=/home/user/.agent-worktrees/cvsd-final-sce-main/exp/o3/e8690; here=$(cd "$(dirname "$0")" && pwd); cd "$E"
test "$(hostname -s)" = host2 || test "${O2ANYHOST:-0}" = 1   # O3 runs batch rounds on host3 with O2ANYHOST=1
o=$here/${1:?}; base=${2:?}; mkdir -p "$o"; cp "$here/${ECO:-eco8.tcl}" "$o/eco.tcl"; : > "$o/allow_master"; for fm in ${O2FLOPS:-} ${O2CFLOPS:-}; do echo "${fm%%:*}" >> "$o/allow_master"; done
e=$(realpath ../shipv20); sp=${SIMPER:-1600}
test -s "$o/eco.tcl"; test ! -e "$o/work"
w=$(mktemp -d /var/tmp/o2r97_${1}.XXXXXXXX); echo "$w" >"$o/work"; echo "$base" > "$o/base"; env | grep -E '^O2(BATCH|BATCHD|BATCHR|SKEW|SKEWCELLS|SKEWCELLSSIB|SKEWMODE|PLAN|PLANTGT|PLANGUARD|RELOAD|RTD|EPS|EPSONLY|SIMR2R|GAP|GAPT|GAPEPS|GAPNOSAVE|RRT|RRTN|RRTSTOP|RELAX|ICGE|ICGT|NOR2R|TGT|DRIFT|PER|CAP|FLOOR|ROOMX|ROOMN|SLIDEN|NATN|SCR|FLOPS|SWAP|SPLIT|CFLOPS)=' > "$o/env" || true
cp "$e/"{physical,pincheck,route,qn3,common,a76}.tcl "$e/SCE_apr.sdc" "$o/eco.tcl" export.tcl size.tcl swap.tcl apply.tcl items.tsv wide.tsv "$w/"
cd "$w"; mkdir -p out DBS tmp pkg/chk pkg/rpt/timingReports
cp -a "$base/pkg/final.dat" DBS/src.dat
cp "$base/out/geometry_final.def" out/geometry_base.def
cp "$base/pkg/chk/SCE_pr.v" out/raw.v
ln -s "$HOME/cvsd_final_apr/b2/"{library,sram_1024x8_t13} .
source "$HOME/cvsd_final_apr/invenv.sh" >/dev/null 2>&1
export TMPDIR=$w/tmp TEMP=$w/tmp TMP=$w/tmp
trap 'cp run.out out/*.rpt out/*.tsv "$o/" 2>/dev/null || true' EXIT
# MAIN 12/17: ECO does not count toward the host2 post-route cap (no capacity.py)
bash "$HOME/.local/state/r1540x/w1-exec/ocfq/unionkit/w3_tool.sh" nice -n 5 timeout -k 300 18000 innovus -no_gui -overwrite -files export.tcl -log run >run.out 2>&1 || { tail -24 run.out;exit 1; }
grep -Fxq O3_TA_DONE run.out
grep -E '^A1|^A2 SI|^E FINAL|^O3|^O2S6|^O2DRC|Signoff Settings:' run.out >"$o/settings.txt"
cp pkg/rpt/timingReports/*summary.gz "$o/"
sha256sum pkg/chk/* > "$o/written.sha256"
/usr/bin/python3 -I "$e/sta.py" "$o" "$o/sta.json"
O3_ALLOW_MASTER="$(cat "$o/allow_master" 2>/dev/null)" /usr/bin/python3 -I "$here/clock_skew.py" final | tee "$o/clock.log" || true
python3 /home/user/.agent-worktrees/cvsd-final-sce-main/exp/o3/w8690ta/pindiff.py out/raw.v pkg/chk/SCE_pr.v > "$o/pindiff.txt"
python3 -I "$e/audit_outputs.py" --strict --summary pkg/chk/SCE_pr.v > "$o/qn.log" 2>&1 || true
grep -q '"met": true' "$o/sta.json" && test "$(grep -c 'differences 0' "$o/clock.log")" = 4 && grep -Fxq 'E FINAL VERIFY antenna 0 place 0 drc 0 conn 0' "$o/settings.txt" || { echo "O3 GATE FAIL (sta/clock/verify)"; exit 3; }
grep -E "^E O3_GUIDE" run.out | awk -v rg="${O2SIMR2R:--0.015}" '{r=$5+0; ic=$11+0; s=$13+0; tb=$17+0; lo=$19+0; if (r<rg+0 || s<0 || ic<0 || tb<0 || lo<0.890) {print "O2 SIM GATE: guide r2r <" rg " or sramin/icgE/tbout <0 or low <0.890, no sims"; exit 4}}' || exit 4
# physical (ICV DRC + LVS) in parallel with 4 sims @$sp a14c golden
bash "$e/phy/check.sh" "$w" "$o/phy" > "$o/phy.log" 2>&1 & ppid=$!
mkdir -p "$o/sim"; cd "$e/sim"
for p in 0 2 5 7; do bash sweep.sh $p $sp "$w" p$sp "$o/sim" a14c > "$o/sim/p${sp}_pat$p.log" 2>&1 & done
prc=0; wait $ppid || prc=$?; wait
for p in 0 2 5 7; do python3 -c "import json;d=json.load(open('$o/sim/p$sp/pat$p/summary.json'));print('PAT$p',d['functional'],d['cycles'],d['golden'],'tchk',d['after10'],d['first_endpoint'],d.get('known_reads'))"; done | tee "$o/simsum.txt"
echo "PHY rc $prc" | tee -a "$o/simsum.txt"
