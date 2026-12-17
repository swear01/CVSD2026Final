#!/bin/bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
c=$1
o=$2
pkg=$c/pkg/chk
for f in "$pkg"/SCE_pr.v "$pkg"/SCE_pg.v; do test -s "$f"; done
qn=$HOME/.local/state/r1540x/w3-exec/qn/audit_outputs.py
xnx=$HOME/cvsd_final_apr/a3-kit/sim/xnx_audit.py
sha256sum "$qn" "$xnx" "$here/empty.py" > "$o/tools.sha256"
rc=0
python3 -I "$here/empty.py" "$pkg/SCE_pr.v" "$pkg/SCE_pg.v" >"$o/empty.txt" || rc=1
head -n 2 "$o/empty.txt"
python3 -I "$qn" --strict --summary "$pkg/SCE_pr.v" >"$o/final_qn.tsv" || rc=1
awk 'NR>1 && $4!="-" || /^#/' "$o/final_qn.tsv"
python3 -I "$xnx" "$pkg/SCE_pr.v" >"$o/xnx"
grep '^TOTAL ' "$o/xnx"
if grep '^SELFLOOP ' "$o/xnx";then rc=1;fi
exit "$rc"
