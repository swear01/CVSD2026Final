#!/bin/bash
# O1 read-only PHY precheck of an O2/O3 ECO export dir (v23 seal flow).
# usage: phy_rerun.sh <src ECO dir> <evidence dir in repo>
# Copies pkg/chk, out/*, pkg/rpt/summaryReport.rpt, the saved SDC/latency/mode files into
# /var/tmp/o1phy.XXXX, then runs ICV DRC + LVS classifier (parallel), preflight, Q25,
# path-group/SI/A76 log audit and SDC audit on the copy. Never writes into <src>.
set -uo pipefail
src=$(cd "$1" && pwd); ev=$2
here=$(cd "$(dirname "$0")" && pwd)
phy=$here/../../a1/si/ship/phy
gdsref=$here/gdsref.py
W=$(mktemp -d /var/tmp/o1phy.XXXX); mkdir -p "$W/c/pkg/chk" "$W/c/out" "$W/ev/pre" "$W/c/sdc" "$ev"
echo "$W" > "$ev/workdir"; echo "$src" > "$ev/source"
cp -p "$src"/pkg/chk/* "$W/c/pkg/chk/"
cp -p "$src"/out/geometry_final.def "$src"/out/*.groups "$src"/out/*.options "$src"/out/*_FINAL.rpt "$src"/out/ant.rpt "$W/c/out/"
cp -p "$src"/pkg/rpt/summaryReport.rpt "$W/c/"
D=$src/pkg/final.dat
cp -p "$D"/mmmc/modes/func_mode/func_mode.sdc "$D"/mmmc/views/av_max/latency.sdc "$W/c/sdc/"
cp -p "$D"/mmmc/views/av_min/latency.sdc "$W/c/sdc/latency_min.sdc"
cp -p "$D"/SCE.mode "$src"/run.out "$W/c/"
(cd "$src" && sha256sum pkg/chk/* out/geometry_final.def pkg/final.dat/mmmc/modes/func_mode/func_mode.sdc) > "$ev/inputs.sha256"
(cd "$W/c" && sed 's#pkg/final.dat/mmmc/modes/func_mode/#sdc/#' "$ev/inputs.sha256" | sha256sum -c) > "$ev/copy_check.txt" || { echo COPY_MISMATCH; exit 1; }
cd "$W/ev"
bash "$phy/run.sh" drc "$W/c" "$W/ev" > drc.log 2>&1 & pd=$!
bash "$phy/run.sh" lvs "$W/c" "$W/ev" > lvs.log 2>&1 & pl=$!
bash "$phy/preflight.sh" "$W/c" "$W/ev/pre" > pre.log 2>&1; echo "pre rc $?" >> pre.log
python3 -I "$gdsref" "$W/c/pkg/chk/SCE.gds" sram_1024x8_t13 287.51 241.93 > q25.txt 2>&1
grep sram_1024x8_t13 "$W/c/out/geometry_final.def" | grep FIXED | sort > def_sram.txt
{ grep -E '^DIEAREA' "$W/c/out/geometry_final.def"; echo "rows $(grep -c '^ROW' "$W/c/out/geometry_final.def")"; echo "fixed_srams $(wc -l < def_sram.txt)"; grep -E 'Total area of (Core|Standard|Macros)|Core Density|# Std Cells' "$W/c/summaryReport.rpt"; } > area.txt
{ for f in "$W"/c/out/*.groups; do echo "$(basename "$f") body_lines=$(grep -vc '^#' "$f")"; done
  for f in "$W"/c/out/*.options; do echo "$(basename "$f") $(grep -c '^|' "$f") table_rows $(md5sum < "$f" | cut -c1-8)"; done
  grep -E '^\| [A-Za-z]' "$W/c/out/presave.options"
  grep -hE '^(A2 SI|A2 GROUPS|A1_A76|E FINAL|O3 VERIFIED)' "$W/c/run.out" | sort -u
  grep -E 'SIAware|setSIMode' "$W/c/SCE.mode"; } > groups_si.txt
{ grep -vE '^\s*#|^\s*$|set_drive 1 |set_max_fanout 20 |set_load -pin_load|set_(in|out)put_delay -add_delay 1 ' "$W/c/sdc/func_mode.sdc"
  echo "io_delay_lines $(grep -cE 'set_(in|out)put_delay -add_delay 1 ' "$W/c/sdc/func_mode.sdc")"
  echo "banned_hits $(grep -ciE 'set_clock_latency|group_path|multicycle|false_path|set_max_delay|set_min_delay|set_ideal|disable_timing|case_analysis' "$W/c/sdc/func_mode.sdc")"
  echo "latency_sdc_bytes $(cat "$W/c/sdc/latency.sdc" "$W/c/sdc/latency_min.sdc" | wc -c)"; } > sdc.txt
# end-to-end clock audit vs the 8650-lt15 TA DB (O2 clock_skew.py): only O2SKW_* cells/nets, declared flop master swaps
# (O3_ALLOW_MASTER) and same-pinset reroutes of nets named in O2SKEW lines may differ. CK_RUNOUTS = run.out of every round since TA.
ckb=${CK_BASE:-/var/tmp/o2r97_e8j.kGI9mvds/out/geometry_base.def}
mkdir -p ck/out; ln -sf "$ckb" ck/out/geometry_base.def; ln -sf "$W/c/out/geometry_final.def" ck/out/geometry_final.def
cat ${CK_RUNOUTS:-} "$W/c/run.out" 2>/dev/null | grep '^O2SKEW ' > ck/run.out
(cd ck && O3_ALLOW_MASTER="${O3_ALLOW_MASTER:-$(cat "$here/../../o2/rows/eco/e8t/allow_master" | tr '\n' ' ')}" python3 -I "$here/../../o2/rows/eco/clock_skew.py" final) > clock_e2e.txt 2>&1; echo "clock rc $?" >> clock_e2e.txt
wait $pd; echo "drc wait $?" >> drc.log
wait $pl; echo "lvs wait $?" >> lvs.log
cp -r drc.log lvs.log pre.log pre clock_e2e.txt q25.txt def_sram.txt area.txt groups_si.txt sdc.txt classify.txt "$ev/" 2>/dev/null
cp drc/rc "$ev/drc.rc"; cp lvs/rc "$ev/lvs.rc"
cp drc/drc_summary.txt drc/drc_results.txt lvs/results.txt lvs/lvs_errors.txt "$ev/"
for k in drc lvs; do rm -rf "$(cat $k/location)"; done
echo "== SUMMARY"
echo "drc rc $(cat "$ev/drc.rc") $(grep -c 'RESULTS: CLEAN' "$ev/drc_summary.txt") CLEAN; nonzero rules $(grep -cE 'v = [1-9]' "$ev/drc_results.txt"); $(grep -E '^(D?M1\.S\.3) ' "$ev/drc_results.txt" | tr -s ' ' | tr '\n' ';')"
echo "lvs rc $(cat "$ev/lvs.rc"); $(grep -o 'SRAM-only classification PASS[^.]*\. ICV raw FAIL\. Top mismatches [0-9]*' "$ev/classify.txt" 2>/dev/null || grep 'LVS Compare Result' "$ev/results.txt")"
grep -E 'Matched (instances|nets|ports)|Unmatched (schematic|layout) blackbox' "$ev/lvs_errors.txt"
tail -n 1 "$ev/pre.log"; grep -E '^TOTAL|^SELFLOOP' "$ev/pre/xnx"
sed -n 2p "$ev/q25.txt"; cat "$ev/area.txt"; cat "$ev/sdc.txt"; grep -vE "^declared_clock_eco_net" "$ev/clock_e2e.txt"
