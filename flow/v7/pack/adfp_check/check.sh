#!/bin/bash
# check.sh : sign-off checks of ONE finished v7 layout run on ADFP: antenna repair if needed, ICV DRC + LVS, spot repair of M1.S.3 if needed, pulse check at the reported period, post-layout simulation of PAT0-5, one-screen summary.
#   load the tools (cb), then in ~/v7runs:   env TAG=fb3 bash chk_fb3/check.sh        THREADS 1..8 (8)
#   reads ~/v7runs/<TAG> and never changes it. Writes ~/v7runs/<TAG>_check (summary.txt = the screen, details.txt = all lines) and, after repairs, ~/v7runs/<TAG>_fix1, _fix2, _fix3
#   P=1.80 simulate at this period instead of the swept one (V7 CLOSE)   REPAIR=0 no repair   CBDK=... course library directory
# Rule decks are the installed ones; the LVS copies get two small additions made here (SRAM black box, ANTENNA pin), as in our checks at home.
set -uo pipefail
K=$(cd "$(dirname "$0")" && pwd -P); B=$(dirname "$K"); L=$B/.lock
die() { echo "NOT STARTED: $*"; exit 1; }
CBDK=${CBDK:-/path/to/cell_library}; ICVD=$CBDK/icv; CELLV=$CBDK/Verilog/tsmc13_neg.v; THREADS=${THREADS:-8}
if [ "${1:-}" != worker ]; then
  TAG=${TAG:-}; R=$B/$TAG
  [ "$(basename "$B")" = v7runs ] || die "the kit must be in a directory named v7runs"
  [[ $TAG =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]] && [ -d "$R" ] || die "no run directory '$R'"
  [[ $THREADS =~ ^[1-8]$ ]] || die "THREADS must be 1..8"; [[ ${P:-1.6} =~ ^[12]\.[0-9]+$ ]] || die "bad P"
  (cd "$K" && sha256sum -c --quiet MANIFEST.sha256) || die "a file of the kit is damaged"
  grep -q '^RUN_END' "$R/result.txt" || die "the layout run $TAG has not ended"
  for f in out/SCE.gds out/SCE_pg.v out/SCE_pr.v out/SCE_pr.sdf out/geometry_final.def apr.out; do [ -s "$R/$f" ] || die "missing $R/$f"; done
  (cd "$CBDK" && md5sum -c --quiet "$K/decks.md5") || die "a course file under $CBDK is missing or is not the version tested at home"
  for t in innovus vcs python3 $([ -n "${ICVWRAP:-}" ] || echo icv icv_nettran); do command -v $t > /dev/null || die "$t not found: load the course tools first (cb)"; done
  [ -e "$B/${TAG}_check" ] && die "$B/${TAG}_check exists: rename it to repeat the checks"
  [ -z "${TEST_ONLY_PARALLEL:-}" ] && { x=$(ps -u "$(id -un)" -o pid=,comm= | grep -Ei 'innovus|dc_shell|common_shell|genus|icv|simv'); [ -z "$x" ] || die "this account already runs an EDA job here:"$'\n'"$x"; }
  if ! mkdir "$L" 2> /dev/null; then read -r h p t < "$L/owner"
    if [ "$h" = "$(hostname)" ] && ! kill -0 "$p" 2> /dev/null; then rm -rf "$L"; mkdir "$L" || die lock; else die "run $t is active (host $h, pid $p); one run at a time"; fi; fi
  echo "$(hostname) $$ ${TAG}_check" > "$L/owner"; mkdir "$B/${TAG}_check"; export TAG CBDK ICVD THREADS CELLV P=${P:-}
  setsid nohup bash "$K/check.sh" worker > "$B/${TAG}_check/worker.log" 2>&1 < /dev/null &
  echo "started checks of $TAG on $(hostname), pid $!, $THREADS threads. Look at: cat $B/${TAG}_check/summary.txt"; exit 0
fi
# ---- worker
C=$B/${TAG}_check; cd "$C" || exit 1; echo "$(hostname) $$ ${TAG}_check" > "$L/owner"; export TMPDIR; TMPDIR=$(mktemp -d "/var/tmp/v7_${TAG}c_XXXX") || exit 1; unset DISPLAY
trap 'rm -rf "$TMPDIR"; grep -q "${TAG}_check" "$L/owner" && rm -rf "$L"' EXIT; trap 'exit 143' TERM INT HUP
say() { echo "$(date +%T) $*" >> progress.txt; { echo "RUNNING (table follows at the end)"; tail -15 progress.txt; } > summary.txt; }
icvrun() { ( cd "$1" && printf '%s\n' "${ICVENV:-:}" 'cd "$(dirname "$0")" || exit 1' "$2" > inside.sh && ${ICVWRAP:-bash} inside.sh > icv.log 2>&1 ); }
drc() { # DIR RUN
  mkdir -p "$1"; cp "$ICVD/drc/ICV13S_8M.drc.rs" "$1/"; cp "$2/out/SCE.gds" "$1/layout.gds"; icvrun "$1" "icv -vue -i layout.gds -c SCE -host_init $THREADS ICV13S_8M.drc.rs"
  { grep -m1 'RESULTS:' "$1/SCE.RESULTS" | tr -s ' '; awk '/^ [A-Z0-9]+\.[A-Z]+\.[0-9]+[A-Za-z]* :/{r=$1} /[1-9][0-9]* violations? found/{n[r]+=$(NF-2)} END{for(r in n)print r,n[r]}' "$1/SCE.LAYOUT_ERRORS" | sort; } > "$1/summary.txt" 2>/dev/null; rm -f "$1/layout.gds"; }
lvs() {
  mkdir -p "$1"; cp "$ICVD"/lvs/{ICV_LVS.rs,ICV_LVS.rs.user_functions,lvs_black_box.rs,tsmc13_lvs.spi} "$1/"; chmod u+w "$1"/*
  grep -qi SRAM_1024X8 "$1/lvs_black_box.rs" || printf '\n\nlvs_black_box_options(equiv_cells = {{ "sram_1024x8_t13", "SRAM_1024X8_T13" }});\n' >> "$1/lvs_black_box.rs"
  sed -i -E 's/^(\.SUBCKT ANTENNA VDD VSS) *$/\1 A/' "$1/tsmc13_lvs.spi"; b=$(for n in A:9 D:7 Q:7; do for ((i=${n#*:};i>=0;i--)); do printf '%s[%d] ' ${n%:*} $i; done; done)
  grep -qi 'SUBCKT SRAM_1024X8' "$1/tsmc13_lvs.spi" || printf '\n\n.SUBCKT SRAM_1024X8_T13 VDD VSS CLK CEN WEN %s\n.ENDS SRAM_1024X8_T13\n' "$b" >> "$1/tsmc13_lvs.spi"
  cp "$2/out/SCE.gds" "$1/layout.gds"; cp "$2/out/SCE_pg.v" "$1/physical.v"
  icvrun "$1" "icv_nettran -outType SPICE -verilog physical.v -outName verilog2spice.sp > nettran.log 2>&1
icv -vue -vueshortALL -create_lvs_short_outputALL -i layout.gds -c SCE -s verilog2spice.sp -stc SCE -sf SPICE -host_init $THREADS ICV_LVS.rs"
  ( cd "$1"; cp SCE.LVS_ERRORS lvs_errors.txt; cp SCE.RESULTS results.txt; grep -E 'LVS Compare Result:|total violations' results.txt; grep -E 'Matched (instances|nets|ports)|Unmatched (schematic|layout)' lvs_errors.txt ) > "$1/summary.txt" 2>&1
  grep -q 'LVS Compare Result: PASS' "$1/summary.txt" || python3 -I "$K/py/lvs_sram.py" "$(dirname "$1")" "$2/out/geometry_final.def" "$1/SCE.net.gz" >> "$1/summary.txt" 2>&1; rm -f "$1/layout.gds"; }
spots() { # M1.S.3 markers of the top cell as "x,y x,y": first corner of each marker, one point per 2 um neighbourhood
  awk 'BEGIN{n=0} /^[A-Z0-9]+\.[A-Z]+\.[0-9]+[A-Za-z]* :/{on=($1=="M1.S.3")} on && /^SCE +\(/{gsub(/[(),]/," "); x=$2; y=$3; for(i=0;i<n;i++) if((x-X[i])^2+(y-Y[i])^2<4) next; X[n]=x; Y[n++]=y; printf "%s%.3f,%.3f",(n>1?" ":""),x,y}' "$1/SCE.LAYOUT_ERRORS"; }
physical() { say "ICV DRC and LVS of $(basename "$2")"; mkdir -p "$1"; drc "$C/$1/drc" "$2"; lvs "$C/$1/lvs" "$2"; say "DRC: $(tr '\n' ' ' < "$1/drc/summary.txt")"; }
repair() { # DIR SETTINGS... : copy of the routed layout $R, repaired and exported again with the layout scripts of this kit (fix/)
  local F=$1 o; shift; mkdir -p "$F"/{DBS,out}; cp -r "$R"/DBS/pr{,.dat} "$F/DBS/"; cp "$R"/{*.tcl,mmmc.view,sram_1024x8_t13_v3.vclef,SCE_apr.sdc,SCE_sign.sdc,netlist.v} "$F/"; cp "$K"/fix/*.tcl "$F/"
  for d in library sram_1024x8_t13; do ln -s "$B/$TAG/$d" "$F/$d"; done; o=$(grep -ohE '\bP=[0-9.]+' "$B/$TAG/TIMES" | tail -1 | cut -d= -f2)
  ( cd "$F"; export NET=netlist.v CPUS=$THREADS P=$o "$@"; echo "$(date '+%F %T') $* P=$o" > TIMES; nice -n 5 innovus -no_gui -overwrite -files apr_v7.tcl -log apr.log > apr.out 2>&1 < /dev/null; echo $? > RC; echo "end $(date '+%F %T')" >> TIMES )
  grep -E '^V7 (ICVFIX|ANT) ' "$F/apr.out" >> progress.txt
  [ -s "$F/out/SCE.gds" ] && [ -s "$F/out/SCE_pr.sdf" ] || { say "repair run failed, see $F/apr.out"; return 1; }; }
R=$B/$TAG; n=0; k=0
if [ "${REPAIR:-1}" = 1 ] && [ "$(grep -c 'No Violations Found' "$R/out/SCE.antenna.rpt")" = 0 ]; then F=$B/${TAG}_fix1
  if [ -e "$F" ]; then say "$F exists, no antenna repair"; else say "antenna repair in $(basename "$F"): $(grep -m1 'Number of pins violated' "$R/out/SCE.antenna.rpt")"; repair "$F" FROM=antfix && { R=$F; k=1; }; fi; fi
physical r0 "$R"
while [ "${REPAIR:-1}" = 1 ] && [ $n -lt 2 ] && [ "$(sed 1d "r$n/drc/summary.txt" | cut -d' ' -f1 | tr '\n' ' ')" = "M1.S.3 " ]; do
  XY=$(spots "r$n/drc"); [ -n "$XY" ] || break; F=$B/${TAG}_fix$((n+k+1)); [ ! -e "$F" ] || { say "$F exists, no repair"; break; }
  say "repair at $XY in $(basename "$F")"; repair "$F" FROM=icvfix XY="$XY" || break
  R=$F; n=$((n+1)); physical r$n "$R"; done
c=$(awk '/^V7 CLOSE/{print $3}' "$R/apr.out" | tail -1); PH=$P; P=${P:-$c}
if [ -n "$P" ]; then say "pulse check from $P"; mkdir -p pulse; ( cd pulse; export RUN=$R CPUS=$THREADS PC=$P PMAX=${PH:-2.00}; nice -n 5 innovus -no_gui -overwrite -files "$K/fix/pulse/pulse.tcl" -log pulse.log > pulse.out 2>&1 < /dev/null )
  grep '^V7 PULSECHK [0-9]' pulse/pulse.out >> progress.txt; [ -n "$PH" ] || P=$(awk '/^V7 PULSECHK .* clean/{print $3}' pulse/pulse.out | tail -1); fi  # without P by hand: the first period where this is clean too
if [ -n "$P" ]; then mkdir -p src ta; cp "$R"/out/SCE_pr.{v,sdf} src/; ln -sfn "$K/00_TB" ta/00_TB; ln -sfn "$B/$TAG/sram_1024x8_t13" ta/sram_1024x8_t13; export TAK=$C/ta CELLV
  for u in 10ps 1ps; do say "post-layout simulation at $P, time step $u"; SIMJ=$(( THREADS<6 ? THREADS : 6 )) bash "$K/sim.sh" post src "$P" $u sim_$u 0 1 2 3 4 5 >> sims.txt 2>&1; done; fi
( python3 -I "$K/py/gdsref.py" "$R/out/SCE.gds" sram_1024x8_t13 287.51 241.93 | grep overlap; python3 -I "$K/py/empty.py" "$R/out/SCE_pr.v" "$R/out/SCE_pg.v"
  python3 -I "$K/py/qn_audit.py" --lib "$CELLV" --strict --summary "$R/out/SCE_pr.v" | awk 'NR>1 && $4!="-" || /^#/'; python3 -I "$K/py/xnx_audit.py" "$R/out/SCE_pr.v" | grep -E '^(TOTAL|SELFLOOP)' ) > audit.txt 2>&1
R0=$(echo "$R" | sed -E "s/_fix[0-9]+$//")  # the first run holds the clock tree synthesis; repaired copies start from its database
( python3 -I "$K/py/clkcheck.py" --net "$R/out/SCE_pr.v" $(for i in "$R0" "$R0"_fix*; do [ -s "$i/apr.out" ] && echo "--log $i/apr.out"; done) --ck "$R0/out/ck_cts.txt"; python3 -I "$K/py/loads.py" "$R/out/SCE_pr.v"; python3 -I "$K/py/power.py" "$R/out/geometry_final.def"
  grep -aoE 'opt_(setup|hold)_target_slack +[-0-9.]+' "$R/DBS/final.dat/SCE.mode" | awk '$2+0 != 0 {n++; print} END {print "target slacks left in the database: " n+0}' ) > rules.txt 2>&1
{ grep -E '^V7 (DIE|ROWS|SIGN|G FINAL|PERIOD|CLOSE|ICVFIX|ANT|PAIR|PAIRCHK|CKCHECK|LOW)' "$R/apr.out"; bash "$K/result.sh" "$R"; for i in r*; do echo "== $i"; cat $i/drc/summary.txt $i/lvs/summary.txt; done; grep "^V7 PULSECHK" pulse/pulse.out; cat sims.txt audit.txt rules.txt progress.txt; } > details.txt 2>&1
bash "$K/table.sh" "$C" "$R" "r$n" "$P" "$c" > table.txt 2>&1; { cat table.txt; echo "CHECK_END $(date '+%F %T')"; } > summary.txt
