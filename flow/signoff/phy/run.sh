#!/bin/bash
set -euo pipefail
kind=$1
candidate=$2
e=$3
F=$HOME/.agent-worktrees/sce365-s3apr/exp/fallback
classifier=$HOME/.local/state/r1540x/w3-exec/gates100/bank/b3865/b3akit/lvs_sram.py
gds="$candidate/pkg/chk/SCE.gds"
pg="$candidate/pkg/chk/SCE_pg.v"
def="$candidate/out/geometry_final.def"
export SCE_EVID="$e/$kind"
mkdir "$SCE_EVID"
SCE_WORK=$(mktemp -d "/tmp/a1phys_${kind}.XXXXXXXX")
export SCE_WORK
cd "$SCE_WORK"
trap 'rc=$?; echo "$rc" > "$SCE_EVID/rc"; if [[ -f icv.log ]];then cp icv.log "$SCE_EVID/"; fi' EXIT
echo "$SCE_WORK" > "$SCE_EVID/location"
echo "$candidate" > "$SCE_EVID/candidate"
mkdir tmp
export TMPDIR=$SCE_WORK/tmp
ulimit -c 0
case $kind in
 drc)
    nice -n 10 timeout -k 300 1800 bash "$F/sce330/icv_drc.sh" "$gds"
    cp drc_summary.txt drc_results.txt drc_layout_errors.txt drc-inputs.sha256 "$SCE_EVID/"
    grep 'RESULTS: CLEAN' drc_summary.txt
    ;;
 lvs)
    nice -n 10 timeout -k 300 1800 bash "$F/sce324/icv_job.sh" "$gds" "$pg"
    cp results.txt lvs_errors.txt layout_errors.txt lvs-inputs.sha256 "$SCE_EVID/"
    grep -E 'LVS Compare Result:|total violations' results.txt
    grep -E 'Matched (instances|nets|ports)|Unmatched (schematic|layout)' lvs_errors.txt
    cmp "$pg" lvs/physical.v
    if ! grep -q 'LVS Compare Result: PASS' results.txt; then
        python3 -I "$classifier" "$e" "$def" "$SCE_WORK/lvs/SCE.net.gz" |tee "$e/classify.txt"
        grep -Fq 'SRAM-only classification PASS. ICV raw FAIL. Top mismatches 0.' "$e/classify.txt"
    fi
    ;;
 *) exit 2;;
esac
grep -F 'IC Validator is done.' icv.log
sha256sum --quiet -c "$kind-inputs.sha256"
cmp "$gds" "$kind/layout.gds"
