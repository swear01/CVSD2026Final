#!/bin/bash
# run_sign.sh <tag> [PAT...]   sign-off of a finished run_apr.sh run (HOST=... to run it there; not on host1: docker)
#   ICV DRC and LVS (+ SRAM-only classifier), SRAM overlap, QN / empty module / X-loop audits, post-layout sims at P (10ps and 1ps).
#   Reads the reports finish.tcl wrote (STA at 2.90 SI on, geom/conn/antenna/pulse width).  P=... overrides the simulation period.
#   ONLY="drc lvs audit sim" selects steps. Result: /var/tmp/v7/sign/<tag>/SUMMARY.txt
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd); tag=$1; shift; HOST=${HOST:-$(hostname -s)}; S=${SCRATCH:-/var/tmp/v7}
[ "$HOST" = "$(hostname -s)" ] || exec ssh -o BatchMode=yes $HOST "P=${P:-} ONLY='${ONLY:-}' SIMJ=${SIMJ:-6} NSRAM=${NSRAM:-32} bash $here/run_sign.sh $tag $*"
R=$S/apr/$tag; SG=$S/sign/$tag; mkdir -p $SG; cd $SG; rm -f TIMES sims.txt; P=${P:-$(grep -oE '\bP=[0-9.]+' $R/TIMES | tail -1 | cut -d= -f2)}; ONLY=${ONLY:-drc lvs audit sim}; pats=${*:-0 1 2 3 4 5}
grep -q '^V7 DONE' $R/apr.out || { echo "$tag not finished"; exit 1; }
t() { echo "$(date +%s) $1 $2" >> $SG/TIMES; }; want() { [[ " $ONLY " == *" $1 "* ]]; }
B=$HOME/.local/state/sce155-cts13-B.0wEcRAm9; Q=$here/inputs/qn_audit.py; X=$HOME/cvsd_final_apr/a3-kit/sim/xnx_audit.py
export EDA_CONTAINER_IMAGE=eda-container; unset DISPLAY; export NSRAM=${NSRAM:-32}
if want drc; then ( t drc start; rm -rf drc; mkdir drc; cd drc; cp $B/candidate/formal-drc/ICV13S_8M.drc.rs .; cp $R/out/SCE.gds layout.gds
  echo "4d2e2825688d33c9e03712a3a55443754e4e2c9d63f8047d446e62d8159f69cd  ICV13S_8M.drc.rs" | sha256sum -c --quiet - || exit 1
  printf 'set +u; source /path/to/tools/icvalidator.sh 2026.03-sp1-1; set -u\nexport SNPSLMD_QUEUE=true\ncd "$1"; icv -vue -i layout.gds -c SCE ICV13S_8M.drc.rs\n' > inside.sh
  /path/to/tools/docker-shell bash /work/inside.sh . > icv.log 2>&1
  { grep -m1 'RESULTS:' SCE.RESULTS; awk '/^ [A-Z0-9]+\.[A-Z]+\.[0-9]+[A-Za-z]* :/{r=$1} /[1-9][0-9]* violations? found/{print r,$(NF-2)}' SCE.LAYOUT_ERRORS; } > summary.txt; t drc end ) & fi
if want lvs; then ( t lvs start; rm -rf lvs; mkdir lvs; cd lvs; for f in ICV_LVS.rs ICV_LVS.rs.user_functions lvs_black_box.rs tsmc13_lvs.spi; do cp $B/candidate/formal-lvs/$f .; done
  cp $R/out/SCE.gds layout.gds; cp $R/out/SCE_pg.v physical.v; cp $B/run117-lvs.sh .; /path/to/tools/docker-shell bash /work/run117-lvs.sh inside . > icv.log 2>&1
  cp SCE.LVS_ERRORS lvs_errors.txt; cp SCE.RESULTS results.txt; { grep -E 'LVS Compare Result:|total violations' results.txt; grep -E 'Matched (instances|nets|ports)|Unmatched (schematic|layout)' lvs_errors.txt
  grep -q 'LVS Compare Result: PASS' results.txt || python3 -I $here/inputs/lvs_sram.py $SG $R/out/geometry_final.def $SG/lvs/SCE.net.gz 2>&1; } > summary.txt; t lvs end ) & fi
if want audit; then ( { python3 -I $here/inputs/gdsref.py $R/out/SCE.gds sram_1024x8_t13 287.51 241.93 | grep overlap
  python3 -I $here/../../flow/signoff/phy/empty.py $R/out/SCE_pr.v $R/out/SCE_pg.v; python3 -I $Q --strict --summary $R/out/SCE_pr.v | awk 'NR>1 && $4!="-" || /^#/'; python3 -I $X $R/out/SCE_pr.v | grep -E '^(TOTAL|SELFLOOP)'; } > audit.txt 2>&1 ) & fi
if want sim; then ( t sim start; rm -rf sim; mkdir -p sim/src; cp $R/out/SCE_pr.{v,sdf} sim/src/; for u in 10ps 1ps; do bash $here/sim.sh post sim/src $P $u sim/$u $pats; done > sims.txt 2>&1; t sim end ) & fi
wait
{ echo "== $tag P=$P  $(date '+%F %T')"; grep -E '^V7 (DIE|ROWS|SIGN|G FINAL)' $R/apr.out
  for f in geom conn antenna; do echo "$f: $(grep -iE 'No DRC|Total Viol|no problems|Problem|No Violations Found|Total number' $R/out/SCE.$f.rpt | tr -s ' \n' ' ')"; done
  python3 -I $here/pg_check.py $R/out/SCE.conn.rpt
  echo "pulse: $(grep -iE 'No viol|VIOL' $R/out/min_pulse_width.rpt | head -2 | tr -s ' \n' ' ')"; grep -E 'Total area of Chip' $R/out/summaryReport.rpt
  [ -s $R/out/ck_cts.txt ] && python3 -I $here/pair_check.py $R/out/SCE_pr.v $R/out/ck_cts.txt "$(cat $R/out/pair.txt 2>/dev/null || echo none)" $R/DBS/final.dat/SCE.mode 2>&1 || echo "FAIL clock pair rule: no clock list out/ck_cts.txt"
  python3 -I $here/settings_check.py $R/DBS/final.dat $R/apr.log 2>&1 || echo "FAIL final settings: check did not run"
  # low pulse at every SRAM clock pin as the simulation sees it (from the SDF), limit 0.895 at the reported period
  python3 -I $here/sdf_low.py $R/out/SCE_pr.sdf $P 0.895 > sdf_low.txt 2>&1; tail -1 sdf_low.txt
  # second, independent clock check (packager); a run branched from another one: PLOG = log of the parent up to the branch point
  if python3 -I $here/../flow_pack/clkcheck.py --net $R/out/SCE_pr.v --log $R/apr.out $(for l in ${PLOG:-}; do echo --log $l; done) --ck $R/out/ck_cts.txt > clkcheck.txt 2>&1 && tail -1 clkcheck.txt | grep -q "CLKCHECK PASS"; then echo "PASS second clock check (clkcheck.py)"; else echo "FAIL second clock check (clkcheck.py): $(tail -2 clkcheck.txt | tr '\n' ' ' | cut -c1-200)"; fi
  for k in drc lvs; do echo "$k: $(tr '\n' ';' < $k/summary.txt 2>/dev/null)"; done; cat audit.txt sims.txt TIMES 2>/dev/null
  [ -s sims.txt ] && echo "$(cat sim/*/05_POST/p*/sim.log 2>/dev/null | grep -A1 'Timing violation in .*u_\(img\|ptr\|wal\)' | grep -c '\$width') SRAM width violations in all SDF simulations (must be 0)"; } | tee SUMMARY.txt
