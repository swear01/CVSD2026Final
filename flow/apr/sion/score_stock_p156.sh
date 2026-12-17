#!/bin/bash
set -eo pipefail
e=/home/user/.local/state/r1540x/w1-exec/dbt100
export W2_BANK23=${3:-0}
export W2_DB=$(realpath "$1")
test -e "$W2_DB.dat"
out=$e/$2; mkdir -p "$out"
d=$(mktemp -d /var/tmp/r1540_w1e_dbt100_score_XXXX)
echo "$d" > "$out/path"
cd "$d"; mkdir tmp out DBS; export TMPDIR=$d/tmp
source "$HOME/cvsd_final_apr/invenv.sh" >/dev/null 2>&1
ulimit -f 131072
score_tcl=$SIHOME/score_0a89_stock_p156.tcl
case "$2" in
 ds/oc_union78_step_rdo_865_aims35/raw|ds/oc_union78_step_rdo_868_aims35/raw) score_tcl=$SIHOME/score_0a89_stock_p156.tcl ;;
esac
bash "$HOME/.local/state/r1540x/w1-exec/ocfq/unionkit/w3_tool.sh" nice -n 10 timeout -k 300 660 innovus -no_gui -overwrite -files "$score_tcl" -log score > score.out 2>&1
grep -q '^W2_SCORE_DONE' score.out
grep -Fxq 'A1_SI_ON G2' score.out
grep -i 'Signoff Settings: SI ' score.out >"$out/si.log"
grep -qi 'Signoff Settings: SI On' "$out/si.log"
if grep -qi 'Signoff Settings: SI Off' "$out/si.log";then exit 32;fi
if [[ "$score_tcl" = "$SIHOME/score_0a89_stock_p156.tcl" ]]; then
 test -s sinks.txt && test -s sinks.meta
 cp sinks.txt sinks.meta "$out/"
 sha256sum sinks.txt > "$out/sinks.sha256"
fi
grep '^E W2_G2' score.out > "$out/g2.txt"
cp families.txt groups.rpt rows.txt wall.tsv worst.rpt routed_rc.tsv "$out/"
python3 "$HOME/.local/state/f1540/b/replay/kit/qarc.py" route.sdf > "$out/qarc.txt"
grep -q 'n values 448' "$out/qarc.txt"
sha256sum route.sdf route.v > "$out/files.sha256"
python3 -I "$e/kit/latency_audit.py" DBS/gate1540.dat > "$out/latency.txt"
python3 -I "$HOME/cvsd_final_apr/a3-kit/sim/xnx_audit.py" route.v > "$out/xnx"
cat "$out/g2.txt" "$out/qarc.txt"
