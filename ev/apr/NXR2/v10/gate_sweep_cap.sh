#!/usr/bin/env bash
# SCE356 copy (20 MB per-case log cap, timeout 7200) of SCE337 gate-level timing-check sweep: TA v2 TB semantics (stb_v2.sv = SCE331 plusarg stress TB + TA v1->v2 I_DELAY patch),
# TA gate_sim.f flags (timing checks ON: +maxdelays -negdelay +neg_tchk, no +notimingcheck), DC netlist + DC SDF.
# usage: gate_sweep.sh TAG NETLIST SDF PERIOD CASEFILE OUTDIR [JOBS]
#   CASEFILE lines: label in.dat gold.dat seam      -> OUTDIR/res_TAG.txt: label PASS|FAIL cycles tviol firstviol_endpoint
set -euo pipefail
TAG=$1 NL=$(readlink -f "$2") SDF=$(readlink -f "$3") PER=$4 CS=$(readlink -f "$5") OUT=$6 J=${7:-16}
ST=$HOME/.local/state/sce337; TB=$ST/stb_v2.sv; SR=$ST/ta2/1151_final/sram_1024x8_t13/sram_1024x8_t13.v
LIB=/path/to/cell_library/Verilog/tsmc13_neg.v
source /path/to/tools/vcs.sh cur >/dev/null 2>&1
mkdir -p "$OUT"; W=$(mktemp -d /var/tmp/sce356-gs-$TAG.XXXX); echo "work=$W host=$(hostname) pgid=$(ps -o pgid= $$)" > "$OUT/job_$TAG.txt"
mkdir -p "$W/03_GATE" "$W/run"; ln -s "$NL" "$W/03_GATE/SCE_syn.v"; ln -s "$SDF" "$W/03_GATE/SCE_syn.sdf"
sed "s/^\`define PERIOD .*/\`define PERIOD    $PER/" "$TB" > "$W/stb.sv"
cd "$W/run"
vcs -full64 +v2k +vcs -sverilog -diag=sdf:verbose +maxdelays -negdelay +neg_tchk +define+GATE ../stb.sv ../03_GATE/SCE_syn.v -v $LIB $SR \
  -top testbench -o simv > vcs.log 2>&1 || { tail vcs.log; exit 1; }
mkdir -p logs
one() { lab=$1 in=$2 gold=$3 k=$4; l=logs/$lab.log
  timeout 7200 ./simv +IN=$in +GOLD=$gold +SEAM=$k 2>&1 | head -c 20000000 > $l || true
  fv=$(grep -m1 -o 'Timing violation in [^ ]*' $l | awk '{print $4}')
  echo "$lab $(grep -q 'PASS!' $l && echo PASS || echo FAIL) $(grep -h 'Sim. Cycle' $l | awk '{print $3}') tviol=$(grep -c 'Timing violation' $l) ${fv:-none} sdferr=$(grep -c -E 'SDF.*rror|Cannot find instance' $l)"; }
export -f one
grep -v '^$' "$CS" | xargs -P $J -L1 bash -c 'one $0 $1 $2 $3' > res.txt
sort res.txt > "$OUT/res_$TAG.txt"; cp vcs.log "$OUT/vcs_$TAG.log"
grep -l 'Timing violation' logs/*.log | head -3 | xargs -r -I{} sh -c 'grep -A1 "Timing violation" {} | head -8' > "$OUT/viol_$TAG.txt" || true
awk -v t=$TAG -v p=$PER '{n++; if($2=="PASS")ps++; if($4!="tviol=0")v++} END{print t, "period", p, "cases", n, "PASS", ps, "cases_with_tviol", v+0}' "$OUT/res_$TAG.txt" | tee "$OUT/sum_$TAG.txt"
cd /; rm -rf "$W"
