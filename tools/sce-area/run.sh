#!/usr/bin/env bash
set -eo pipefail

usage() {
    cat <<'EOF'
Usage: run.sh SOURCE_TREE [top|banks|raw|history|map_write|map_read|cap|g4]...

Map the selected SCE partitions at 1.780 ns in DC Y-2026.03. The default
is all eight, in order. SOURCE_TREE supplies the RTL, 02_SYN/SCE_dc.sdc,
and both SRAM slow synthesis DBs. It may be a checkout or an archive
of the same source layout. Compatible RTL uses the partition and
parameter layout in generate.py. CORES defaults to 1.

Example from the tools checkout:
    tools/sce-run/sce-run.sh -t sce-area -e /var/tmp/sce-area-evidence \
        -- bash tools/sce-area/run.sh /path/to/source-tree top banks

sce-run.sh seals input SHA-256s and modules/<part>/{area.rpt,references.rpt,
dc.log,status.log,pgid.txt,watch.log}. On a license or DesignWare
failure, look for FAILFAST.txt at the evidence root. Area reports
describe isolated partitions.
The banks report contains the 24 SRAM macros. The G4 report includes
both lookahead instances. Clock and area results are diagnostic.
EOF
}

if [[ ${1:-} == --help || ${1:-} == -h ]]; then
    usage
    exit 0
fi
if (($# == 0)); then
    usage >&2
    exit 2
fi

flow=$(cd -- "$(dirname -- "$0")" && pwd)
watch="$flow/../sce-run/dc-watch.sh"
: "${SCE_WORK:?run through tools/sce-run/sce-run.sh}"
: "${SCE_EVID:?run through tools/sce-run/sce-run.sh}"
evidence=$(realpath -- "$SCE_EVID")
source_tree=$(realpath -- "$1")
shift
if (($# == 0)); then set -- top banks raw history map_write map_read cap g4; fi

rtl="$source_tree/exp/area/sce255-24k-raw/rtl"
sdc="$source_tree/02_SYN/SCE_dc.sdc"
export SRAM_1K_DB="$source_tree/sram_1024x8_t13/sram_1024x8_t13_slow_syn.db"
export SRAM_8K_DB="$source_tree/sram_8192x8_t13/sram_8192x8_t13_slow_syn.db"
export STD_DB=/path/to/cell_library/SynopsysDC/db/slow.db
if [[ -r /path/to/cell_library/SynopsysDC/db/slow.db ]]; then
    STD_DB=/path/to/cell_library/SynopsysDC/db/slow.db
fi
for input in "$sdc" "$STD_DB" "$SRAM_1K_DB" "$SRAM_8K_DB"; do
    if [[ ! -r $input ]]; then
        printf 'missing or unreadable input: %s\n' "$input" >&2
        exit 2
    fi
done

export CYCLE=1.780 CORES=${CORES:-1}
unset FAST EXTRA_SDC ICG_SKEW
printf 'source_tree=%s\n' "$source_tree" > "$SCE_WORK/source.txt"
if [[ -e $source_tree/.git ]]; then
    git -C "$source_tree" rev-parse HEAD >> "$SCE_WORK/source.txt"
fi
sha256sum "$flow"/{generate.py,map.tcl,run.sh} "$watch" "$sdc" "$rtl"/* \
    "$STD_DB" "$SRAM_1K_DB" "$SRAM_8K_DB" > "$SCE_WORK/inputs.sha256"
modules="$SCE_WORK/modules"
python3 -B "$flow/generate.py" "$rtl" "$modules" "$@"
source /path/to/tools/synthesis.sh 2026.03
set -u
run_part() (
    cd "$modules/$1"
    cp "$flow/map.tcl" .
    cp "$sdc" SCE_dc.sdc
    sha256sum design.sv part.tcl map.tcl SCE_dc.sdc *.svh > generated-inputs.sha256
    mkdir -p "$PWD/tmp"
    export TMPDIR="$PWD/tmp" TMP="$PWD/tmp" TEMP="$PWD/tmp"
    { date -Is; printf 'host=%s part=%s cycle=%s cores=%s\n' "$(hostname -s)" "$1" "$CYCLE" "$CORES"; } > status.log
    trap 'interrupted=130' INT TERM
    interrupted=0
    setsid --wait bash -c 'printf "%s\n" "$$" > pgid.txt; exec dc_shell -f map.tcl' > dc.log 2>&1 &
    launch_pid=$!
    while [[ ! -s pgid.txt ]] && kill -0 "$launch_pid" 2>/dev/null; do
        ((interrupted == 0)) || break
        sleep 0.05
    done
    if [[ ! -s pgid.txt ]]; then
        kill -TERM "$launch_pid" 2>/dev/null || true
        wait "$launch_pid" 2>/dev/null || true
        printf 'DC launcher did not provide a process group ID\n' >> status.log
        exit 1
    fi
    pgid=$(cat pgid.txt)
    bash "$watch" dc.log "$pgid" "$evidence" > watch.log 2>&1 &
    watch_pid=$!
    rc=0
    if ((interrupted == 0)); then
        wait "$launch_pid" || rc=$?
    fi
    ((interrupted == 0)) || rc=$interrupted
    count_members() {
        ps -eo pgid= | awk -v g="$pgid" '$1==g{n++} END{print n+0}'
    }
    members=$(count_members)
    if ((members > 0)); then
        kill -TERM -- "-$pgid" 2>/dev/null || true
        for _ in {1..10}; do
            sleep 1
            members=$(count_members)
            ((members > 0)) || break
        done
    fi
    if ((members > 0)); then
        kill -KILL -- "-$pgid" 2>/dev/null || true
        wait "$launch_pid" 2>/dev/null || true
        members=$(count_members)
    fi
    if ((members > 0)); then
        kill -TERM "$watch_pid" 2>/dev/null || true
    fi
    watch_rc=0
    wait "$watch_pid" || watch_rc=$?
    printf 'dc_exit=%s pgid=%s members=%s\nwatch_exit=%s\n' "$rc" "$pgid" "$members" "$watch_rc" >> status.log
    date -Is >> status.log
    ((rc == 0 && members == 0 && watch_rc == 0)) || exit 1
    [[ -s area.rpt && -s references.rpt ]]
    grep -q "^SCE290_MAPPED $1 " dc.log
)
for module in "$@"; do
    printf 'BEGIN %s %s\n' "$module" "$(date -Is)"
    run_part "$module"
    printf 'DONE %s %s\n' "$module" "$(date -Is)"
done
