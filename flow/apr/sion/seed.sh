#!/bin/bash
set -euo pipefail
name=$1; seed=$2
case $seed in 8[0-9][0-9][0-9]) ;; *) exit 2;; esac
k=$HOME/.local/state/r1540x/w1-exec; r=$k/dbt100; tag=oc_$name; v=$r/$tag
test -s "$v/reclaim.v"
(cd "$SIHOME"; sha256sum -c "$name.sha256")
grep -Fxq 'FIT DONE' "$v/fitsum.txt"
cd "$r"
pl=ds/${tag}_${seed}${SFX:?}
d=${pl}_aims35
hostname -s > "$pl.host"
# Publish the stock decision while the tool is running, on the draw host.
watcher="${WATCH_PY:-/home/user/.agent-worktrees/cvsd-final-sce-main/exp/a1/rankfix/watch.py}"
/usr/bin/python3 -u "$watcher" "$PWD/$d" > "$pl.decision.log" 2>&1 &
watch_pid=$!
trap 'kill "$watch_pid" 2>/dev/null || true' EXIT
nice -n 10 bash "$SIHOME/run_one_g3r.sh" "$tag" "0.$seed" > "$v/draw_$seed.log" 2>&1
wait "$watch_pid"
trap - EXIT
grep -Fxq route "$d/decision"
grep -Fxq ROUTED "$d/done"
grep -Fq "NL $NLR NU $NUR " "$pl/floorplan.txt"
db=$(cat "$d/location")/DBS/pr_trim
cmp "$v/reclaim.v" "$(cat "$d/location")/netlist.v"
cmp "$v/qcap.tcl" "$(cat "$d/location")/qcap.tcl"
mkdir -p "$d/raw_handoff"
python3 -I stable_hash.py "$db" "$d/raw_handoff"
{ hostname -s; echo "$db"; echo "$v/reclaim.v"; echo "$r/$d"; } > "$d/raw_handoff/host_db_inputs.txt"
bash "$SIHOME/score_stock_p156.sh" "$db" "$d/raw" 0
if grep -q '^SELFLOOP ' "$d/raw/xnx"; then exit 3; fi
