#!/bin/bash
# E1 v23.2 (B) ECO round launcher = launch_eco_r8.sh with: base may be HOST:/path (TA work dir of c96kit/ta.sh or a previous E1 round),
# scratch /var/tmp/v232e1.<step>.*, outputs exp/o2/rows/eco/v232e1/<step>, sims via /var/tmp/v232e1/simkit/sweep.sh (1 ps, TA TB v3,
# E2 A105 monitor; MON PASS required). Runs on host3. usage: [ECO=eco8.tcl] [O2*/O3* env] launch_e1.sh STEP BASE
set -eo pipefail
E=/home/user/.agent-worktrees/cvsd-final-sce-main/exp/o3/e8690; here=$(cd "$(dirname "$0")" && pwd); cd "$E"
o=$here/v232e1/${1:?}; base=${2:?}; mkdir -p "$o"; cp "$here/${ECO:-eco8.tcl}" "$o/eco.tcl"; : > "$o/allow_master"; for fm in ${O2FLOPS:-} ${O2CFLOPS:-} ${O2QNX2:-} ${O2CKSZ:-}; do echo "${fm%%:*}" >> "$o/allow_master"; done
e=$(realpath ../shipv20); sp=${SIMPER:-1600}; SK=/var/tmp/v232e1/simkit
test -s "$o/eco.tcl"; test ! -e "$o/work"
if [[ $base == *:* ]]; then   # remote base: copy the three inputs locally
  bh=${base%%:*}; bp=${base#*:}; lb=$(mktemp -d /var/tmp/v232e1.base_${1}.XXXXXXXX); mkdir -p "$lb/pkg/chk" "$lb/out"
  rsync -aL "$bh:$bp/pkg/final.dat" "$lb/pkg/"; rsync -a "$bh:$bp/pkg/chk/SCE_pr.v" "$lb/pkg/chk/"; rsync -a "$bh:$bp/out/geometry_final.def" "$lb/out/"
  echo "$base" > "$lb/origin"; base=$lb
fi
w=$(mktemp -d /var/tmp/v232e1.${1}.XXXXXXXX); echo "$w" >"$o/work"; echo "$base" > "$o/base"; env | grep -E '^O[23][A-Z0-9]*=' > "$o/env" || true
cp "$e/"{physical,pincheck,route,qn3,common,a76}.tcl "$e/SCE_apr.sdc" "$o/eco.tcl" export.tcl size.tcl swap.tcl apply.tcl items.tsv wide.tsv "$w/"
cd "$w"; mkdir -p out DBS tmp pkg/chk pkg/rpt/timingReports
cp -a "$base/pkg/final.dat" DBS/src.dat
cp "$base/out/geometry_final.def" out/geometry_base.def
cp "$base/pkg/chk/SCE_pr.v" out/raw.v
ln -s "$HOME/cvsd_final_apr/b2/"{library,sram_1024x8_t13} .
source "$HOME/cvsd_final_apr/invenv.sh" >/dev/null 2>&1
export TMPDIR=$w/tmp TEMP=$w/tmp TMP=$w/tmp
trap 'cp run.out out/*.rpt out/*.tsv "$o/" 2>/dev/null || true' EXIT
inv() { bash "$HOME/.local/state/r1540x/w1-exec/ocfq/unionkit/w3_tool.sh" nice -n 5 timeout -k 300 18000 innovus -no_gui -overwrite -files export.tcl -log run >run.out 2>&1; }
if ! inv; then
  # E1 12/20: Innovus 25.1 segfaults in export after O2RELOAD restores (e8j4/e8l/e8o/e8q). Finish = re-export the last saved best state
  # (DBS/o2cur<k>.dat = start or last KEEP) with eco_noop.tcl; the loop log becomes run_loop.out and its declarations go to clock_skew via O2PRIORLOG.
  last=$(ls -d DBS/o2cur*.dat.dat 2>/dev/null | sort -V | tail -1)
  if [ -n "$last" ] && grep -q 'Segmentation fault' run.out && ! grep -Fxq O3_TA_DONE run.out; then
    echo "E1 FINISH: segfault, re-export from $last" | tee -a "$o/finish.txt"
    # o2cur DBs are mid-ECO (guide SDC @1.600, fillers deleted, no DRC pass): finish = same eco.tcl with every step disabled (O2CAP=0, all
    # other O2*/O3* step vars unset) so its tail (DRC repair, SCE_apr.sdc restore, fillers, clock_map check) runs (e8t: eco_noop failed presave period)
    mv run.out run_loop.out; cp run_loop.out "$o/run_loop.out"; cp -aL "$last" DBS/fin.dat; rm -rf DBS/src.dat; mv DBS/fin.dat DBS/src.dat   # copy first: o2cur libs/lef link into DBS/src.dat (e9a)
    pl="$w/run_loop.out${O2PRIORLOG:+:$O2PRIORLOG}"; ex=${O2EXCL:-}
    for v in $(env | grep -oE '^O[23][A-Za-z0-9_]*=' | tr -d =); do unset "$v"; done
    export O2CAP=0 O2PRIORLOG="$pl"; [ -n "$ex" ] && export O2EXCL="$ex"
    inv || { tail -24 run.out; exit 1; }
    grep -E '^O2S6 kept|^O2SKEW .*KEPT|^O2FLOP .*KEPT|^O2RELOAD saved' run_loop.out >> "$o/finish.txt" || true
  else tail -24 run.out; exit 1; fi
fi
grep -Fxq O3_TA_DONE run.out
grep -E '^A1|^A2 SI|^E FINAL|^O3|^O2S6|^O2DRC|^E O3_GUIDE|Signoff Settings:' run.out >"$o/settings.txt"
cp pkg/rpt/timingReports/*summary.gz "$o/"
sha256sum pkg/chk/* > "$o/written.sha256"
/usr/bin/python3 -I "$e/sta.py" "$o" "$o/sta.json"
O3_ALLOW_MASTER="$(cat "$o/allow_master" 2>/dev/null)" /usr/bin/python3 -I "$here/clock_skew_e1.py" final | tee "$o/clock.log" || true
python3 /home/user/.agent-worktrees/cvsd-final-sce-main/exp/o3/w8690ta/pindiff.py out/raw.v pkg/chk/SCE_pr.v > "$o/pindiff.txt"
python3 -I "$e/audit_outputs.py" --strict --summary pkg/chk/SCE_pr.v > "$o/qn.log" 2>&1 || true
grep -q '"met": true' "$o/sta.json" && test "$(grep -c 'differences 0' "$o/clock.log")" = 4 && grep -Fxq 'E FINAL VERIFY antenna 0 place 0 drc 0 conn 0' "$o/settings.txt" || { echo "E1 GATE FAIL (sta/clock/verify)"; exit 3; }
grep -E "^E O3_GUIDE" run.out | awk -v rg="${O2SIMR2R:--0.015}" '{r=$5+0; ic=$11+0; s=$13+0; tb=$17+0; lo=$19+0; if (r<rg+0 || s<0 || ic<0 || tb<0 || lo<0.890) {print "E1 SIM GATE: guide r2r <" rg " or sramin/icgE/tbout <0 or low <0.890, no sims"; exit 4}}' || exit 4
bash "$e/phy/check.sh" "$w" "$o/phy" > "$o/phy.log" 2>&1 & ppid=$!
mkdir -p "$o/sim"; cd "$SK"
for p in 0 2 5 7; do bash sweep.sh $p $sp "$w" p$sp "$o/sim" a14c > "$o/sim/p${sp}_pat$p.log" 2>&1 & done
prc=0; wait $ppid || prc=$?; wait
for p in 0 2 5 7; do python3 -c "import json;d=json.load(open('$o/sim/p$sp/pat$p/summary.json'));print('PAT$p',d['functional'],d['cycles'],d['golden'],'tchk',d['after10'],d['first_endpoint'],d.get('known_reads'),'knownCK',d.get('known_ck'))"; echo "PAT$p $(cat $o/sim/p$sp/pat$p/mon.txt 2>/dev/null | head -1)"; done | tee "$o/simsum.txt"
echo "PHY rc $prc" | tee -a "$o/simsum.txt"
np=$(grep -c 'MON A105 PASS checks=2 viol=0' "$o/simsum.txt" || true); echo "E1 MON $np/4 PASS" | tee -a "$o/simsum.txt"
