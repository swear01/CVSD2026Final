#!/bin/bash
# xmargin.sh <SCE_pr.v> <SCE_pr.sdf> <period> <out prefix>   predicted setup margin of a late X at every flop, clock gate and SRAM pin (PrimeTime, about 1 min, host1)
# STA and Innovus do not show it: an X arrives as late as a rise but is checked with the setup limit of a fall (or the other way round).
# margin = STA slack of the edge - (longer limit - shorter limit). CHECK = pins below 0; allowed only if a simulation shows that no X reaches them late.
H=$(cd "$(dirname "$(readlink -f "$0")")" && pwd); export NL=$(readlink -f "$1") SDF=$(readlink -f "$2") P=$3 OUT=$(readlink -m "$4") LIBD=${LIBD:-/var/tmp/v7/ovh/pl/kit/lib}
[ -s "$NL" ] && [ -s "$SDF" ] && [ -n "$P" ] && [ -n "$4" ] || { sed -n 2p "$0"; exit 2; }
set --; W=$(mktemp -d /var/tmp/v7xm.XXXX); trap 'rm -rf $W' EXIT; cd "$W" || exit 2; rm -f "$OUT".rise "$OUT".fall; source /path/to/tools/primetime.sh >/dev/null 2>&1
nice -n 10 pt_shell -f "$H/xmargin.tcl" > "$OUT.log" 2>&1 < /dev/null; [ -s "$OUT.rise" ] && [ -s "$OUT.fall" ] || { echo "XMARGIN FAIL: no PrimeTime result, see $OUT.log"; exit 3; }
grep -E '^(cell|internal net) arcs' "$OUT.log"; python3 -I "$H/xmargin.py" "$SDF" "$OUT" "$P"
