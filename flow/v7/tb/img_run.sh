#!/bin/bash
# usage: [ENGINE=vcs|verilator] [DBG=1] [RTL="files"] [NETLIST=n.v SDF=n.sdf PERIOD=1.6] [MAXC=n] img_run.sh image.raw [seams=32]
# Runs one 188x128 raw image through the DUT against the C++ golden (tb/gold.cpp). One compiled simulator is cached per DUT and reused.
# Output: "<image> seams=<n> PASS|FAIL cycles=<n> errors=<n>"; work dir (log, DBG trace.txt) printed with KEEP=1 or on FAIL. Exit 0 = PASS.
. "$(dirname "$(readlink -f "$0")")/common.sh"
img=$(readlink -f "${1:?usage: img_run.sh image.raw [seams]}"); n=${2:-32}; [ -f "$img" ] || { echo "no file $img"; exit 2; }
[ -n "${DBG:-}" ] && DEF="${DEF:-} +define+DBG"
build_gold; build_img
W=$IMGD/runs/$(basename "$img" .raw)_s$n; rm -rf "$W"; mkdir -p "$W"
"$BIN/gold" "$img" "$n" "$W/in.dat" "$W/gold.dat" || exit 2
args="+IN=$W/in.dat +GOLD=$W/gold.dat +SEAM=$n +MAXC=${MAXC:-600000}"; [ -n "${PERIOD:-}" ] && args="$args +PERIOD=$PERIOD";
# log capped at 300 MB so a tchk flood cannot fill the disk (never run gate sims without SDF)
( cd "$W" && "$IMGD/simv" $args 2>&1 | head -c 300000000 > sim.log )
res=$(grep -h '^RESULT' "$W/sim.log" | head -1); [ -n "$res" ] || res="RESULT FAIL(no result line)"
[ -n "${DBG:-}" ] && grep -h '^SEAM' "$W/sim.log" > "$W/trace.txt"
echo "$(basename "$img") seams=$n ${res#RESULT }"
if [[ $res == *PASS* ]]; then [ -n "${KEEP:-}" ] || [ -n "${DBG:-}" ] || rm -rf "$W"; [ -z "${KEEP:-}" ] || echo "  dir $W"; exit 0; fi
echo "  dir $W (sim.log)"; exit 1
