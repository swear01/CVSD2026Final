#!/bin/bash
# SCE393 12/07 m1q: draw_m3_run.snap + QCAP soft guides. compliant copy: CTS screen in child session (cts393_stats_sep.tcl), CLKGUARD period==SDC before ctsopt
# SCE380 12/06 J1S 97p90 (v16 recipe NL50/NU47 PMD .90 SDC 1.68 PULSE_PER 1.68) + restruct-off (nr_patch.sh)
# SCE380 J5b APR draw (P90 recipe = SCE387 run_backups.sh; changes: J5b netlist, APR SDC CYCLE $CYC (opt 1.600), G2 at 1.60/1.59)
# usage: draw.sh ARM DENSITY NL NU PEER NETLIST CYC
set -eo pipefail
S=${DS:-$HOME/.local/state/sce380/j5b}
K=$HOME/.local/state/sce380/newnl
D=$HOME/.local/state/sce376
arm=$1; density=$2; lower=$3; upper=$4; peer=$5; net=$6; cyc=$7
dest=$S/$arm
mkdir "$dest"
w=$(mktemp -d /var/tmp/r1540_w1e_dbt100_pl_$arm.XXXXXX)
cd "$w"
trap 'rc=$?; date -Is >> "$dest/times"; echo "$rc" > "$dest/exit"' EXIT
printf '%s\n' "$PWD" > "$dest/location"
date -Is > "$dest/times"
ps -o pgid= -p $$ | xargs > "$dest/pgid"
mkdir tmp DBS out ref
cp -a "$D"/*.tcl "$D"/{ENV.txt,SCE_apr.sdc,sram_1024x8_t13.vclef,library,mmmc.view,sram_1024x8_t13} .
cp "$K/flow3n.tcl" flow.tcl
sed -i "s/^  set_clock_latency 0.5 .*$/  # use only T3 latency/" common.tcl
cp "$K"/{meas.tcl,g2state.tcl,census2.tcl} .
cp "$HOME/.local/state/sce380/eco3b/run.tcl" run.tcl
cp "$net" netlist.v
half=$(python3 -c "print($cyc/2)")
cp "$HOME/.local/state/sdcta/SCE_apr_T3.sdc" SCE_apr.sdc  # SDCTA 12/08: TA SCE_dc.sdc text (CYCLE line + 4 removed lines), replaces the DC export
sed -i -E "s|^set CYCLE [0-9.]+ |set CYCLE $cyc |" SCE_apr.sdc
grep -c "^set CYCLE $cyc ;" SCE_apr.sdc | grep -qx 1
test "$(grep -c '^create_clock -period \$CYCLE ' SCE_apr.sdc)" -eq 1
sha256sum netlist.v flow.tcl apr.tcl trim3.tcl SCE_apr.sdc > "$dest/inputs.sha256"
python3 "$K/mkflow.py" "$D/flow3.tcl" generated-flow.tcl
cmp generated-flow.tcl flow.tcl
python3 - <<'PYL'
from pathlib import Path
for n in ('apr.tcl','flow.tcl'):
    p=Path(n); lines=p.read_text().splitlines(keepends=True)
    ii=[i for i,t in enumerate(lines) if 'catch {set_clock_latency -source $el $mm $rf 0' in t]
    assert len(ii)==1,n
    lines[ii[0]]='  catch {reset_clock_latency -source [get_ports i_clk] -clock [get_clocks i_clk]}\n'
    assert any('set_ccopt_property update_io_latency false' in l for l in lines)
    p.write_text(''.join(lines))
p=Path('apply3.tcl')
s=p.read_text(); assert s.count('setMultiCpuUsage -localCpu 8')==1
p.write_text(s.replace('setMultiCpuUsage -localCpu 8','setMultiCpuUsage -localCpu 4'))
PYL
source $HOME/.local/state/sce380/j6nr/nr_patch.sh
# SCE393 K arm: CTS gate list X2-X8 + CTS-stage screen
cp $HOME/.local/state/sce393/apr/cts393_stats.tcl $HOME/.local/state/sce393/apr/cts393_stats_sep.tcl $HOME/.local/state/sce393/apr/cts393_screen.tcl $HOME/.local/state/sce393/apr/g2v_procs.tcl .
python3 - <<'PYX'
s=open('flow.tcl').read()
a='set SPLIT [envd SPLIT 0]\n'; assert s.count(a)==1
s=s.replace(a,'set_ccopt_property clock_gating_cells {TLATNCAX2 TLATNCAX3 TLATNCAX4 TLATNCAX6 TLATNCAX8}\nputs "SCE393 CGCELLS [get_ccopt_property clock_gating_cells]"\n'+a)
c='tsum cts\n'; assert s.count(c)==1
s=s.replace(c,c+'source cts393_stats_sep.tcl\nif {[envd SCREEN 1] && ($::sce393_avg > 1.22 || $::sce393_big > 0 || $::sce393_outgap < 0.30)} {puts "SCE393 SCREEN FAIL avg $::sce393_avg big $::sce393_big outgap $::sce393_outgap"; exit 7}\nputs "SCE393 SCREEN OK"\n')
open('flow.tcl','w').write(s)
PYX
grep -q 'SCE393 CGCELLS' flow.tcl
# SCE380 12/07 m3: ICGE path group (USER RULING: priority only) after the CTS screen, before ctsopt
python3 - <<'PYG'
s=open('flow.tcl').read()
a='puts "SCE393 SCREEN OK"\n'; assert s.count(a)==1
g="""if {[envd GRP 0] >= 1} {
  set ie [get_pins -of [get_cells -hier -filter "ref_name=~TLATNCA*"] -filter "name==E"]
  if {[sizeof_collection $ie] == 0} { puts "SCE380GRP FAIL ICGE empty"; exit 8 }
  group_path -name ICGE -from [all_registers] -to $ie; setPathGroupOptions ICGE -effortLevel high -weight [envd GW 5]
  set c [report_timing -late -path_group ICGE -max_paths 3000 -nworst 1 -collection]
  puts "SCE380GRP ICGE endpoints [sizeof_collection $ie] weight [envd GW 5] paths [sizeof_collection $c] wns [get_property [index_collection $c 0] slack]"
}
"""
open('flow.tcl','w').write(s.replace(a,a+g))
PYG
grep -q 'SCE380GRP ICGE endpoints' flow.tcl
awk '{print} /^saveDesign DBS\/place$/ {print "puts \"SCE387_J1 PLACE_SAVED\""; print "exit"; found++} END{if (found!=1) exit 1}' apr.tcl > place_only.tcl
# SCE380 12/07 m-arm (MAIN / Fable R3): pre-CTS margin = in-tool setupTargetSlack PRESTS for place_design + optDesign -preCTS only; reset to the recipe pre-CTS value (default 0) before the place DB is saved. SDC untouched.
python3 - <<'PYM'
s=open('place_only.tcl').read()
a='place_design\n'; b='optDesign -preCTS\n'; assert s.count(a)==1 and s.count(b)==1
s=s.replace(a,'setOptMode -setupTargetSlack [envd PRESTS 0.0]; puts "SCE380M PRESTS set [envd PRESTS 0.0] before place_design"\n'+a)
s=s.replace(b,b+'setOptMode -setupTargetSlack 0.0; puts "SCE380M PRESTS reset 0.0 after optDesign -preCTS"\n')
open('place_only.tcl','w').write(s)
PYM
grep -c 'SCE380M PRESTS' place_only.tcl | grep -qx 2
# SCE393 12/07 m1q (MAIN ruling: instance-group soft guide = floorplan-side constraint): source $QCAP right before the PRESTS/place_design lines
cp "$QCAP" qcap.tcl; sha256sum qcap.tcl >> "$dest/inputs.sha256"
python3 - <<'PYQ'
s=open('place_only.tcl').read()
a='setOptMode -setupTargetSlack [envd PRESTS 0.0]'; assert s.count(a)==1
open('place_only.tcl','w').write(s.replace(a,'source qcap.tcl\n'+a))
PYQ
grep -c '^source qcap.tcl' place_only.tcl | grep -qx 1
source ~/cvsd_final_apr/invenv.sh >/dev/null 2>&1 || true

while IFS= read -r line; do [[ -z $line ]] || export "$line"; done < ENV.txt
export NET=netlist.v CH=0 CPUS=4 CSKFIX=0 POST=0 POSTOPT=0 PULSE_PER=1.68 PULSE_STOP=0 OUTINS=0.40 NL=$lower NU=$upper PMD=$density STS=0.02 CEN=0
for kv in $XKV; do export "$kv"; done; echo "PMD=$density PRESTS=$PRESTS $XKV" > "$dest/knobs"
export TMPDIR=$PWD/tmp TMP=$PWD/tmp TEMP=$PWD/tmp CDS_TMPDIR=$PWD/tmp
STOP=cts SCE378_TCL=place_only.tcl timeout -k 300 10800 innovus -no_gui -overwrite -files run.tcl -log j5_place > j5_place.out 2>&1 </dev/null
grep -Fx 'SCE387_J1 PLACE_SAVED' j5_place.out
grep -E "^SCE393 QCAP groups" j5_place.out | tee "$dest/qcap.txt" | grep -q .
grep -Fx "SCE363 DENS PMD=$density" j5_place.out
grep -E "^SCE334 DIE .*NL $lower NU $upper" j5_place.out > "$dest/floorplan.txt"
p=DBS/place.dat/SCE.place.gz
test "$(stat -c %s "$p")" -gt 111
hash=$(tail -c +112 "$p" | sha256sum | cut -d' ' -f1)
echo "$hash" > "$dest/place-sha.tmp"; mv "$dest/place-sha.tmp" "$dest/place-sha"
[ "$peer" = NONE ] || while ! test -s "$S/$peer/place-sha"; do if test -s "$S/$peer/exit"; then break; fi; sleep 3; done
if test -s "$S/$peer/place-sha"; then [[ $hash != "$(cat "$S/$peer/place-sha")" ]] || { echo 'duplicate placement across draws'; exit 9; }; fi
# duplicate-place check by instance dump (place-sha is not stable across saves): compare with every md5 in /home/user/.local/state/r1540x/w1-exec/dbt100/placemd5/
cp $HOME/.local/state/sce380/ecokit/instmd5.tcl .; mkdir -p /home/user/.local/state/r1540x/w1-exec/dbt100/placemd5
innovus -no_gui -nowin -files instmd5.tcl -log instmd5 > instmd5.out 2>&1 </dev/null; im=$(grep '^SCE380 INSTMD5' instmd5.out | awk '{print $3}'); test -n "$im"
for f in /home/user/.local/state/r1540x/w1-exec/dbt100/placemd5/*; do [ -e "$f" ] || continue; if [ "$(cat $f)" = "$im" ] && [ "$(basename $f)" != "$arm" ]; then echo "duplicate placement of $(basename $f)"; echo "DUP $(basename $f)" > "$dest/dup"; exit 9; fi; done
echo "$im" > /home/user/.local/state/r1540x/w1-exec/dbt100/placemd5/$arm
if [ "${PLACEONLY:-0}" = 1 ]; then echo PLACED > "$dest/done"; exit 0; fi
