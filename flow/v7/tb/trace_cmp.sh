#!/bin/bash
# usage: [RTL=...] [ENGINE=...] trace_cmp.sh image.raw [seams=32]
# Runs the RTL with +define+DBG on the image, dumps the same trace from v7/model/arch.cpp (-m 12) and shows the first difference.
. "$(dirname "$(readlink -f "$0")")/common.sh"
img=$(readlink -f "${1:?usage: trace_cmp.sh image.raw [seams]}"); n=${2:-32}
[ "$BIN/dump_arch" -nt "$ROOT/v7/model/arch.cpp" ] && [ "$BIN/dump_arch" -nt "$TBD/dump_arch.cpp" ] || g++ -O2 -std=c++17 "$TBD/dump_arch.cpp" -o "$BIN/dump_arch" || exit 2
o=$SCR/trace_$(basename "$img" .raw); mkdir -p "$o"
"$BIN/dump_arch" -m 12 -n $n "$img" > "$o/ref.txt"
DBG=1 KEEP=1 "$TBD/img_run.sh" "$img" $n | tee "$o/run.txt"
d=$(grep '^  dir' "$o/run.txt" | awk '{print $2}'); [ -n "$d" ] || d=$(ls -dt $SCR/img_*/runs/$(basename "$img" .raw)_s$n | head -1)
grep -h '^SEAM' "$d/sim.log" > "$o/rtl.txt"; python3 -I "$TBD/trace_cmp.py" "$o/ref.txt" "$o/rtl.txt"
