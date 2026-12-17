#!/bin/bash
# O2 12/17: early SRAM-low screen at CTS (PULSE_STOP_X default 1, MINLOW_X default 0.856); set PULSE_STOP_X=0 to disable.
# SCE393 12/08 full393k = full393h + SKEW>0 -> source sk393.tcl (absolute target_skew) before SPLIT
# SCE393 12/08 full393h = full393g + chmod -R u+w on the scratch copy (96r KEEP source DBs are read-only)
# SCE393 12/08 full393g = full393s + aim_grp.tcl (AIM=1; AIM_W weight, AIM_SADJ slackAdjustment ctsopt..pro2, reset before r2o_repair)
# SCE393 12/08 full393d: also strips screen/CGCELLS/CLONE lines already present in m1q-recipe source flow.tcl
# SCE393 12/07 compliant copy: CTS screen in child session (cts393_stats_sep.tcl), CLKGUARD period==SDC before ctsopt
# SCE393 FULL (CTS->pr_trim->meas) from a saved place DB; CTS-only A/B from a saved place DB. usage: cts393.sh NAME SRC_DS_ARM ARM OUTINS   (ARM: P plain | K gating X2-X8 | KC K+clone_clock_gates); on the host where SRC ran
set -eo pipefail
name=$1; src=$2; arm=$3; oi=$4; S=/home/user/.local/state/r1540x/w1-exec/dbt100/ds
dest=$S/$name; mkdir "$dest"
SW=$(cat $S/$src/location)
w=$(mktemp -d /var/tmp/r1540_w1e_dbt100_cts_${name}.XXXXXX)
trap 'rc=$?; date -Is >> $dest/times; echo $rc > $dest/exit' EXIT
printf '%s\n' "$w" > $dest/location; date -Is > $dest/times
cd $w
cp -a $SW/. . ; chmod -R u+w . ; rm -f j5_*.log* j5_*.out j1s_* j5_* ; rm -rf DBS/cts* DBS/route* DBS/pr* DBS/pro2* DBS/power* tmp; mkdir -p tmp out

grep -Fqx '  catch {reset_clock_latency -source [get_ports i_clk] -clock [get_clocks i_clk]}' flow.tcl
grep -Fq 'set_ccopt_property update_io_latency false' flow.tcl
grep -Fxq IOLAT=0 ENV.txt
grep -Fxq SPLIT=1 ENV.txt
test "$arm" = K
test "$oi" = 0.50
test "${SDCPER:-}" = "${CYC:?}"
test -s instdump.txt
export DRAW_TICKET="$dest"
grep -c '^  ecoRoute$' apply3.tcl | grep -qx 1; sed -i '/^  ecoRoute$/i\  foreach g [dbGet -e top.fPlan.groups.name qcap_*] { deleteInstGroup $g }' apply3.tcl; grep -c deleteInstGroup apply3.tcl | grep -qx 1
DRAW_PLACE=$(md5sum instdump.txt | cut -d' ' -f1)
DRAW_INPUT=$( { sha256sum netlist.v SCE_apr.sdc qcap.tcl; echo "$arm $oi $GRP $GW $STS_X $AIM $AIM_W $AIM_SADJ $SKEW"; } | sha256sum | cut -d' ' -f1)
export DRAW_INPUT DRAW_PLACE
patch --batch --forward --fuzz=0 -p1 < /home/user/.local/state/r1540x/research-draw/draw.diff
sed -i -e '/^source cts393_stats_sep.tcl$/d' -e '/^set_ccopt_property clock_gating_cells /d' -e '/^puts "SCE393 CGCELLS/d' -e '/^set_ccopt_property clone_clock_gates /d' -e '/^puts "SCE393 CLONE/d' -e '/^source cts393_stats.tcl$/d' -e '/SCE393 SCREEN FAIL/d' -e '/^puts "SCE393 SCREEN OK"$/d' -e '/SCE393 CTSONLY done/d' flow.tcl
python3 - "$arm" <<'PYX'
import sys
arm=sys.argv[1]; s=open('flow.tcl').read()
a='set SPLIT [envd SPLIT 0]\n'; assert s.count(a)==1
pre=''
if arm in('K','KC'):
    pre+='set_ccopt_property clock_gating_cells {TLATNCAX2 TLATNCAX3 TLATNCAX4 TLATNCAX6 TLATNCAX8}\nputs "SCE393 CGCELLS [get_ccopt_property clock_gating_cells]"\n'
if arm=='KC':
    pre+='set_ccopt_property clone_clock_gates true\nputs "SCE393 CLONE [get_ccopt_property clone_clock_gates]"\n'
s=s.replace(a,pre+a)
c='tsum cts\n'; assert s.count(c)==1
s=s.replace(c,c+'source cts393_stats_sep.tcl\nif {[envd CTSONLY 0]} {puts "SCE393 CTSONLY done"; exit}\nif {[envd SCREEN 1] && ($::sce393_avg > 1.22 || $::sce393_big > 0 || $::sce393_outgap < 0.30)} {puts "SCE393 SCREEN FAIL avg $::sce393_avg big $::sce393_big outgap $::sce393_outgap"; exit 7}\nputs "SCE393 SCREEN OK"\n')
open('flow.tcl','w').write(s)
PYX
if awk -v s="${SKEW:-0}" 'BEGIN{exit !(s+0>0)}'; then cp $HOME/.local/state/sce393/apr/sk393.tcl . ; python3 - <<'PYK'
s=open("flow.tcl").read(); a="set SPLIT [envd SPLIT 0]\n"; assert s.count(a)==1
s=s.replace(a,"source sk393.tcl\n"+a); open("flow.tcl","w").write(s)
PYK
fi
if [ -n "${R2S:-}" ]; then python3 - <<'PYR'
import os
s=open('flow.tcl').read()
a='if {[envd GRP 0] >= 1} {\n'; assert s.count(a)==1
s=s.replace(a,'setPathGroupOptions reg2reg -slackAdjustment %s; puts "SCE155R2S set %s"\n'%(os.environ['R2S'],os.environ['R2S'])+a)
b='if {$SPLIT} {\n  stage r2o_repair\n'; assert s.count(b)==1
s=s.replace(b,'setPathGroupOptions reg2reg -slackAdjustment 0; puts "SCE155R2S removed"; catch {reportPathGroupOptions} e; puts "SCE155R2S opts $e"\n'+b)
open('flow.tcl','w').write(s)
PYR
fi
if [ "${AIM:-0}" = 1 ]; then cp $HOME/.local/state/sce393/aim/aim_grp.tcl . ; python3 - <<'PYA'
s=open('flow.tcl').read()
a='if {[envd GRP 0] >= 1} {\n'; assert s.count(a)==1
s=s.replace(a,'source aim_grp.tcl; aim_log screen\n'+a)
b='if {$SPLIT} {\n  stage r2o_repair\n'; assert s.count(b)==1
s=s.replace(b,'aim_log pro2\nif {$::aimA != 0} { foreach g {SRAMQ_L WINB} { setPathGroupOptions $g -effortLevel high -weight $::aimW -slackAdjustment 0 }; puts "SCE393AIM SADJ removed"; catch {reportPathGroupOptions} e; puts "SCE393AIM opts $e" }\n'+b)
c='saveDesign DBS/pr\n'; assert s.count(c)==1
s=s.replace(c,'aim_log final\n'+c)
open('flow.tcl','w').write(s)
PYA
grep -c 'aim_log' flow.tcl | grep -qx 3; fi
cp $HOME/.local/state/sce393/apr/cts393_stats.tcl $HOME/.local/state/sce393/apr/cts393_stats_sep.tcl $HOME/.local/state/sce393/apr/cts393_screen.tcl $HOME/.local/state/sce393/apr/g2v_procs.tcl .
test $(grep -c '^source cts393_stats.tcl$' flow.tcl) -eq 0; test $(grep -c '^source cts393_stats_sep.tcl$' flow.tcl) -eq 1
source ~/cvsd_final_apr/invenv.sh >/dev/null 2>&1 || true
python3 -I "$SIHOME/switch.py"
while IFS= read -r line; do [[ -z $line ]] || export "$line"; done < ENV.txt
export NET=netlist.v CH=0 CPUS=4 CSKFIX=0 POST=0 POSTOPT=0 PULSE_PER=1.68 PULSE_STOP=${PULSE_STOP_X:-1} MINLOW=${MINLOW_X:-0.856} OUTINS=$oi STS=${STS_X:-0.02} CEN=0 CTSONLY=0
export TMPDIR=$PWD/tmp TMP=$PWD/tmp TEMP=$PWD/tmp CDS_TMPDIR=$PWD/tmp
python3 - <<'PYGUARD'
from pathlib import Path
f=Path('cts393_stats_sep.tcl')
s=f.read_text()
# Preserve both clock audits. The separate 1.590 diagnostic spawns another
# Innovus process. The actual cull uses the control's in-flow postCTS report.
a=s.index('catch {exec env DB=cts')
b=s.index('set p1 [sce393_clk post_screen]',a)
f.write_text(s[:a]+s[b:])
f=Path('flow.tcl')
s=f.read_text()
p='stage route\n'; assert s.count(p)==1
lo='for {set k 0} {$k < 8} {incr k} {\n'; assert s.count(lo)==1
s=s.replace(lo,'for {set k 0} {$k < 5} {incr k} {\n')
st='  if {$stall >= 3} { puts "SCE334 LOOP stall: best loop $bk"; break }\n'; assert s.count(st)==1
s=s.replace(st,st+'  if {$k == 4} { puts "O3 LOOPCAP 4 (MAIN 12/16): best loop $bk"; break }\n')
s=s.replace(p,'''set rr [get_property [report_timing -late -from [all_registers] -to [all_registers] -max_paths 1 -collection] slack]
puts "W2_CTSOPT r2r $rr control -0.039"
source $::env(HOME)/.local/state/r1540x/w4-exec/wall_rc.tcl
w2_wall_rc W2_CTSOPT.rpt
set decision [file join $::env(DRAW_TICKET) decision]
set deadline [expr {[clock seconds]+1800}]
while {![file exists $decision]} {
  if {[clock seconds]>$deadline} {error "no draw decision"}
  after 5000
}
set fd [open $decision r]
set action [string trim [read $fd]]
close $fd
if {$action eq "cull"} {puts "W2_CULLED"; exit}
if {$action ne "route"} {error "bad draw decision"}
'''+p)
f.write_text(s)
PYGUARD
SCE378_TCL=flow.tcl bash "$HOME/.local/state/r1540x/w1-exec/ocfq/unionkit/w3_tool.sh" timeout -k 300 7200 innovus -no_gui -overwrite -files run.tcl -log cts_run > cts_run.out 2>&1 </dev/null
# O3 12/17: cull checks must precede the postRoute greps (set -e exited before CULLED_LOW was written, 8675)
if grep -q "^SCE334 STOP pulse cts" cts_run.out; then grep "^SCE334 STOP pulse cts" cts_run.out > "$dest/low_cull"; echo CULLED_LOW > "$dest/done"; exit 0; fi
if grep -qx W2_CULLED cts_run.out; then echo CULLED > "$dest/done"; exit 0; fi
grep -Fxq 'A1_SI_ON postRoute' cts_run.out
grep -q -- '-routeWithSiDriven true' cts_run.cmd
grep -E '^SCE393|^SCE334 OUTINS|^SCE380GRP|IMPCCOPT-1261' cts_run.out > $dest/cts.txt
# O2 12/17 (MAIN): CTS-stage SRAM low early screen; MINLOW 0.856 @PULSE_PER 1.68 ~ low@1.600 0.890 (TA offsets 8710 +0.028, 8725 +0.034; lenient)
grep '^SCE376 V3_SPLIT_ROUTED' cts_run.out
test -s DBS/pr && test -d DBS/pr.dat
trimlog=j5_trim.out
if ! SCE378_TCL=apply3.tcl CPUS=4 bash "$HOME/.local/state/r1540x/w1-exec/ocfq/unionkit/w3_tool.sh" timeout -k 300 3600 innovus -no_gui -overwrite -files run.tcl -log j5_trim > "$trimlog" 2>&1 </dev/null; then
  grep -q '^SCE376 FAIL no non-root CLKINVX4 with 28 exclusive SRAM CLK' "$trimlog" || exit 6
  cp "$HOME/.local/state/sce381/trim381.tcl" retry_trim381.tcl
  sed 's/^  source trim3.tcl$/  source retry_trim381.tcl/' apply3.tcl > retry_apply.tcl
  trimlog=j5_trim381.out
  SCE378_TCL=retry_apply.tcl CPUS=4 bash "$HOME/.local/state/r1540x/w1-exec/ocfq/unionkit/w3_tool.sh" timeout -k 300 3600 innovus -no_gui -overwrite -files run.tcl -log j5_trim381 > "$trimlog" 2>&1 </dev/null
fi
grep '^SCE376 TRIM_OK' "$trimlog" > "$dest/trim.txt"
test -s DBS/pr_trim && test -d DBS/pr_trim.dat
python3 - "$dest" <<'PYAU'
import gzip,re,sys
from pathlib import Path
files=sorted(p for p in Path('DBS/pr_trim.dat').rglob('*') if p.is_file() and (p.name.endswith('.sdc') or p.name.endswith('.sdc.gz')))
assert files
rows=[]
for p in files:
    body=gzip.open(p,'rt').read() if p.suffix=='.gz' else p.read_text()
    n=len(re.findall(r'^\s*set_clock_latency\b',body,re.M))
    rows.append(f'{p}\t{n}')
Path(sys.argv[1],'final_latency.tsv').write_text('\n'.join(rows)+'\n')
print('W2 LATENCY',rows)
PYAU
python3 "$HOME/.local/state/r1540x/w4-exec/kit/latency_audit.py" DBS/pr_trim.dat > "$dest/latency.log"
echo ROUTED > "$dest/done"
