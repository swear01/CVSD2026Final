#!/bin/bash
# bash check.sh /absolute/workdir /absolute/new-evidence-directory
set -euo pipefail
[[ $# == 2 && $1 == /* && $2 == /* ]] || exit 2
here=$(cd "$(dirname "$0")" && pwd)
c=$(realpath -e "$1")
mkdir -p "$(dirname "$2")"
mkdir "$2"
o=$(realpath -e "$2")
trap 'rc=$?; echo "$rc" >"$o/rc"' EXIT
inputs=("$c"/pkg/chk/{SCE.gds,SCE_pg.v,SCE_pr.v} "$c/out/geometry_final.def")
for f in "${inputs[@]}"; do [[ -s $f ]] || { echo "Missing $f" >&2; exit 2; };done
sha256sum "${inputs[@]}" > "$o/inputs.sha256"
hostname -s > "$o/host"
bash "$here/preflight.sh" "$c" "$o" | tee "$o/preflight.log"
bash "$here/run.sh" lvs "$c" "$o" >"$o/lvs.log" 2>&1 & lvs_pid=$!
bash "$here/run.sh" drc "$c" "$o" >"$o/drc.log" 2>&1 & drc_pid=$!
rc=0
wait "$lvs_pid" || rc=1
wait "$drc_pid" || rc=1
cat "$o/lvs.log" "$o/drc.log"
sha256sum --quiet -c "$o/inputs.sha256"
exit "$rc"
