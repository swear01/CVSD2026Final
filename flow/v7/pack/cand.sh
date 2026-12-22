#!/bin/bash
# cand.sh LAYOUT WORK : candidate package of one signed-off layout. Run on host2, at most 2 cores. Nothing is uploaded and no file gets a submission name.
#   LAYOUT  directory with SHA256SUMS, apr/ (netlist.v out/ DBS/final*) and sign/ (drc lvs sim/10ps sim/1ps), e.g. /var/tmp/v7/keep/v71i_70_1.68. It is only read.
#   WORK    new directory; the results are in WORK/pkg, the simulations of the unpacked archive in WORK/unpk.
# Environment:
#   CRIT  required: one sentence for the report about the critical paths of this layout (see LAYOUT/apr/out/final.tsv)
#   RST   optional sentence about reset runs on this post-layout netlist (only when they were made on it)
#   FM    fm.log of 03_GATE against SCE_pr.v (default LAYOUT_fm/fm.log)      TAG  archive prefix (default: last part of LAYOUT)
#   SYN   02_SYN directory; its netlist must be LAYOUT/apr/netlist.v          BASE directory with rtl/SCE.v rtlsrc/ sim_rtl/ sim_gate/ of that netlist
#   DUTY  the apr.out files of this layout and of every layout it was branched from, back to the clock tree synthesis (default LAYOUT/apr/apr.out)
#   TRIAL reason; needed for a layout that misses the clock gate (main, 12/23 04:50). The package then gets NOT_FOR_SUBMISSION.txt and submit/prep.sh refuses it.
#   NAT   v6.txt and v71.txt with the cycles of the natural images            NOSIM=1 stops after the archives
set -euo pipefail; F=$(cd "$(dirname "$0")" && pwd); K=$(readlink -f "$1"); [ ! -e "$2" ] || { echo "$2 exists"; exit 1; }; : "${CRIT:?}"
TAG=${TAG:-$(basename "$K")}; FM=${FM:-${K}_fm/fm.log}; SYN=${SYN:-/var/tmp/v7/syn/v71b_2.30u0.40i0.35/02_SYN}; BASE=${BASE:-/var/tmp/v7pack/v71i_70_candidate_work}; NAT=${NAT:-/var/tmp/v7pack/nat}
die() { echo "STOP: $*"; exit 1; }; body() { grep -vE '^#|^//|\((DATE|VERSION|PROGRAM) ' "$1" | LC_ALL=C sort; }; md() { md5sum < "$1" | cut -c1-32; }
for f in "$FM" "$SYN/Netlist/SCE_syn.v" "$BASE/rtl/SCE.v" "$NAT/v71.txt" "$K"/{SHA256SUMS,apr/netlist.v,apr/DBS/final,sign/drc/SCE.RESULTS,sign/lvs/lvs_errors.txt}; do [ -e "$f" ] || die "$f missing"; done
(cd "$K"; sha256sum -c --quiet SHA256SUMS) || die "LAYOUT checksums"
n=$(md "$K/apr/netlist.v"); [ "$n" = "$(md "$SYN/Netlist/SCE_syn.v")" ] && [ "$n" = "$(md "$BASE/sim_gate/03_GATE/SCE_syn.v")" ] || die "netlist $n is not that of SYN or of the gate simulation"
m=$(dirname "$FM")/MD5; grep -q "$n" "$m" && grep -q "$(md "$K/apr/out/SCE_pr.v")" "$m" || die "the equivalence check is of other netlists"
python3 -I "$F/loads.py" "$K/apr/out/SCE_pr.v" || die "cells without a load: dummy loads are forbidden (TA #1000298)"
# clock gate: own check of the final netlist and PASS of the sign-off for the same kind of clock step
j=$(mktemp); gate=ok; python3 -I "$F/clkcheck.py" --net "$K/apr/out/SCE_pr.v" --ck "$K/apr/out/ck_cts.txt" $(for d in ${DUTY:-$K/apr/apr.out}; do echo "--log $d"; done) --json "$j" || gate="own clock check failed"
mode=$(grep -oE '"mode": "[a-z]+"' "$j" | cut -d'"' -f4); case $mode in pair) w='clock pair';; none) w='no clock cell changed by hand';; *) w='';; esac
if [ "$gate" = ok ] && [ "$(grep -iE '(^|[^a-z])pass([^a-z]|$)' "$K/sign/SUMMARY.txt" | grep -viE 'fail|not ok' | grep -ciF "$w")" = 0 ]; then gate="no PASS for \"$w\" in sign/SUMMARY.txt"; fi
python3 -I "$F/power.py" "$K/apr/out/geometry_final.def" || die "power rings or stripes"
! grep -nE '\b(GATE|POST|FSDB)\b' "$BASE/rtl/SCE.v" || die "the RTL knows the simulation stage (TA #999960)"
# target slacks （原文略，見課程討論區 #991015） (TA #991015)
ts=$(grep -aoE 'opt_(setup|hold)_target_slack +[-0-9.]+' "$K/apr/DBS/final.dat/SCE.mode" | awk '$2+0 != 0' | tr '\n' ' ' || true); [ -z "$ts" ] || { [ "$gate" = ok ] && gate="" || gate="$gate; "; gate="${gate}saved database keeps $ts"; }
echo "gate, clock $mode: $gate"; [ "$gate" = ok ] || [ -n "${TRIAL:-}" ] || die "gate"
mkdir -p "$2"; W=$(readlink -f "$2"); cd "$W"; mv "$j" clk.json; mkdir -p run/DBS fig ev; cp -rL "$K/apr/out" run/; cp "$K/apr/netlist.v" run/

# 1. database; stale check markers are cleared by saving it again, and the result is compared
set +u; source /path/to/tools/innovus.sh cur >/dev/null 2>&1; set -u
mk=$K/apr/DBS/final.dat/SCE.marker.gz; nm=0; [ ! -e "$mk" ] || nm=$(zcat "$mk" | grep -acE '^[0-9]+( -?[0-9]+){10,}' || true); echo "markers in the database: $nm"
if [ "$nm" -gt 0 ]; then
  mkdir -p db/in db/DBS; cp "$K/apr/DBS/final" db/in/; cp -rL "$K/apr/DBS/final.dat" db/in/; chmod -R u+w db; cd db
  echo "source $W/db/in/final; cd $W/db; puts \"MK0 [llength [dbGet top.markers -e]]\"; clearDrc; saveDesign DBS/final; exit" > s.tcl
  timeout 900 innovus -no_gui -overwrite -files s.tcl -log s.log > s.out 2>&1 < /dev/null; grep '^MK0' s.out
  cat > t.tcl <<'T'
source DBS/final; setMultiCpuUsage -localCpu 2; puts "MK1 [llength [dbGet top.markers -e]]"
extractRC; timeDesign -postRoute -prefix S -outDir tr; timeDesign -postRoute -hold -prefix S -outDir tr
saveNetlist SCE_pr.v -excludeCellInst {FILL64 FILL32 FILL16 FILL8 FILL4 FILL2 FILL1 ANTENNA}
set_analysis_view -setup {av_max} -hold {av_min}; write_sdf -max_view av_max -min_view av_min SCE_pr.sdf; puts TDONE; exit
T
  timeout 1500 innovus -no_gui -overwrite -files t.tcl -log t.log > t.out 2>&1 < /dev/null; grep -q '^TDONE' t.out && grep '^MK1 0$' t.out || die "restore of the saved database"
  for f in v sdf; do cmp <(body SCE_pr.$f) <(body "$K/apr/out/SCE_pr.$f") || die "$f differs after saving again"; done
  w() { zcat "$1" | grep -m1 'WNS (ns)'; }; for f in .summary _hold.summary; do
    [ "$(w tr/S$f.gz | cut -d'|' -f3)" = "$(w "$K/apr/out/timingReports/SCE_postRoute$f.gz" | cut -d'|' -f3)" ] || die "SCE_postRoute$f: WNS differs after saving again"; done
  for f in SCE.mode mmmc/modes/func_mode/func_mode.sdc viewDefinition.tcl; do cmp <(body DBS/final.dat/$f) <(body "$K/apr/DBS/final.dat/$f") || die "$f differs after saving again"; done
  echo "database saved again without markers: netlist, SDF, WNS, modes and SDC same"; cd "$W"; D=$W/db/DBS
else D=$K/apr/DBS; fi
cp "$D/final" run/DBS/; cp -rL "$D/final.dat" run/DBS/; chmod -R u+w run

# pulse-width and minimum-period check of the tool at the reported period (the exported report is at CYCLE 2.90)
PS=$(grep -oE '^post T=[0-9.]+' "$K/sign/sims.txt" | sort -u | cut -d= -f2); [ "$(echo "$PS" | wc -l)" = 1 ] || die "simulations at several periods"
if [ "$(grep -cE "^V7 PERIOD $PS .* pulse clean" "$K/apr/apr.out")" = 0 ]; then mkdir -p pulse
  ( cd pulse; export RUN=$W/run CPUS=2 PC=$PS PMAX=$PS; timeout 1500 innovus -no_gui -overwrite -files "$F/adfp_check/pulse.tcl" -log pulse.log > pulse.out 2>&1 < /dev/null ); [ "$(grep -c "^V7 PULSECHK $PS clean" pulse/pulse.out)" = 1 ] || die "pulse check at $PS"; fi
echo "pulse width and period check at $PS: clean"

# 2. pictures
mkdir -p shot/04_APR; cp "$F"/shot/{run.sh,shot.tcl} shot/; cp run/DBS/final shot/04_APR/; cp -r run/DBS/final.dat shot/04_APR/
echo "$USER:x:$(id -u):$(id -g)::/work:/bin/bash" > shot/pw; echo "$USER:x:$(id -g):" > shot/gr
timeout 1500 docker run --rm --cpus 2 -u "$(id -u):$(id -g)" -e HOME=/work -e USER="$USER" -v "$W/shot/pw:/etc/passwd:ro" -v "$W/shot/gr:/etc/group:ro" -v "$W/shot:/work" -v /apps:/apps:ro --network host --entrypoint /bin/bash eda-container /work/run.sh
python3 -I - "$W" <<'P'
import sys; from PIL import Image
for f in ('full_chip.png', 'sram_zoom.png'):
    i = Image.open(f'{sys.argv[1]}/shot/{f}').convert('RGB'); x0, y0, x1, y1 = i.convert('L').point(lambda v: 255 * (v > 8)).getbbox()
    assert x1 - x0 > 900 and y1 - y0 > 600, f'{f}: empty picture'
    i.crop((max(0, x0 - 16), max(0, y0 - 16), min(i.width, x1 + 12), min(i.height, y1 + 18))).save(f'{sys.argv[1]}/fig/{f}')
P
cp "$K/sign/drc/SCE.RESULTS" ev/drc_results.txt; cp "$K/sign/drc/summary.txt" ev/drc_summary.txt; cp "$K/sign/lvs/lvs_errors.txt" ev/; cp "$K/sign/lvs/summary.txt" ev/lvs_summary.txt; python3 -I "$F/report/render_txt.py" ev fig

# 3. numbers, report, archives
I="--run $W/run --syn $SYN --sign $K/sign --sim $BASE/sim_rtl --sim $BASE/sim_gate --sim $K/sign/sim/10ps --sim $K/sign/sim/1ps"
# the hand-typed counts belong to RTL be030e1e: verification session 2069d01c and the cycle split of PAT2 + PAT5
python3 -I "$F/mkfacts.py" --out facts $I --fm "$FM" --clk clk.json --nat "$NAT" --set ImgCount=776 --set HsPass=1,165 --set CycIn=13,068 --set CycOut=10,006 --set CycScan=31,870 --set CycBt=3,641 --set CycJoin=2,240 --set "CritText=$CRIT" --set "RstText=${RST:+ $RST}"
cat facts/facts.md; bash "$F/report/build.sh" facts fig report
python3 -I "$F/pack7.py" $I --rtl "$BASE/rtl/SCE.v" --rtldir "$BASE/rtlsrc" --pdf report/team055_report.pdf --out pkg --nsram 32 --candidate "$TAG"
[ "$gate" = ok ] || echo "NOT FOR SUBMISSION: $gate. $TRIAL" | tee pkg/NOT_FOR_SUBMISSION.txt
[ -z "${NOSIM:-}" ] || exit 0

# 4. unpack and simulate, reset and SRAM-input monitor
bash "$F/unpack_sim.sh" "pkg/${TAG}_adfp_candidate.tar.gz" unpk 2; bash "$F/rstmon.sh" "$W/unpk"; echo CAND_END
