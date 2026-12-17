#!/bin/bash
set -euo pipefail
case "${3:?expected WORKDIR OUTPUTDIR DESIGN}" in a14c|v20) design=$3;; *) exit 2;;esac
host=$(hostname -s)
case "$host" in host2|host4|host3);; *) exit 2;;esac
work=$(realpath "${1:?}")
mkdir -p "${2:?}"
out=$(realpath "$2")
cd "$(dirname "$(realpath "$0")")"
exec 9>"$out/.bracket.lock"
flock -n 9 || exit 9
test -s "$work/pkg/chk/SCE_pr.v"
test -s "$work/pkg/chk/SCE_pr.sdf"
if [[ ! -e "$out/inputs.sha256" ]]; then
    (cd "$work/pkg/chk"; sha256sum SCE_pr.v SCE_pr.sdf) >"$out/inputs.sha256"
    echo "$design" >"$out/design"
fi
test "$(cat "$out/design")" = "$design"
verify_inputs() { (cd "$work/pkg/chk"; sha256sum --quiet -c "$out/inputs.sha256"); }
verify_inputs
slots=/tmp/a1_ship_slots_"$(id -u)"
mkdir -p "$slots"
run_point(){
    local p=$1 ps=$2 slot=$3 rc=0
    local sub="$out/p$ps/pat$p"
    if [[ -s "$sub/summary.json" && -s "$sub/rc" ]];then
        echo "Checking completed PAT$p $ps"
        return 0
    fi
    # Avoid replacing an earlier incomplete experiment or its logs.
    if [[ -e "$sub" ]];then
        mv "$sub" "$sub.failed.$(date +%s).$BASHPID"
    fi
    exec 8>"$slots/$slot"
    flock -x 8
    /usr/bin/python3 -I headroom.py
    verify_inputs
    echo "$(date -Is) $host PAT$p $ps slot=$slot"
    bash sweep.sh "$p" "$ps" "$work" "p$ps" "$out" "$design" >"$out/p${ps}_pat$p.log" 2>&1 || rc=$?
    echo "$(date -Is) PAT$p $ps rc=$rc"
    test -s "$sub/summary.json" && test -s "$sub/rc" && test "$rc" -le 1
}
collect(){
    local rc=0 pid
    for pid in "${pids[@]}";do wait "$pid" || rc=1;done
    verify_inputs
    if (( rc ));then echo "Incomplete run. Inspect logs in $out" >&2;return 3;fi
}
pids=()
for ps in 1580 1600 1620 1640 1660; do
    run_point 0 "$ps" "$(((ps-1580)/20))" &
    pids+=("$!")
done
collect
python3 -I results.py "$out" "$design" pat0
lowest=$(cat "$out/lowest_ps")
if [[ $lowest != NONE ]];then
    pids=()
    for p in 2 5 7;do
        run_point "$p" "$lowest" "${#pids[@]}" &
        pids+=("$!")
    done
    collect
fi
python3 -I results.py "$out" "$design" all
cat "$out/results.tsv" "$out/verdict"
