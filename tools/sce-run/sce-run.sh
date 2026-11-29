#!/usr/bin/env bash
# sce-run.sh — SCE ticket launcher with managed scratch lifecycle.
#
# Usage:
#   tools/sce-run/sce-run.sh -t TICKET [-e EVIDENCE_DIR] [-r REF_PATH]... [-k] -- CMD [ARGS...]
#
#   -t TICKET     ticket id, e.g. sce305 (used in dir names)
#   -e DIR        evidence dir (default: ~/.local/state/TICKET-<stamp>)
#   -r PATH       read-only reference input; exposed in $SCE_WORK/ref/<basename>
#                 as a hardlink tree when on the same filesystem, else a symlink.
#                 Never copied with cp -a.
#   -k            keep the scratch dir on exit (debug only; still writes evidence)
#
# Rules (CVSD SCE dispatch rule, 11/30):
#   1. Scratch lives on disk: /var/tmp/TICKET.XXXXXX, never /tmp (tmpfs).
#   2. On exit (any status) the same trap copies small evidence files
#      (*.sha256 *.log *.rpt *.txt *.csv *.tsv *.md *.json *.tcl *.sdc *.f, <= 5 MiB)
#      into the evidence dir, writes EVIDENCE.sha256 there, then deletes the
#      scratch dir including bulky copies (gds/def/sdf/vcd/fsdb/lib/db/spef/dat).
#   3. Reference inputs are hardlinked/symlinked read-only, not copied.
#      Dump VCD/FSDB only for the window you need; it is deleted on exit.
#
# Inside CMD, use: $SCE_WORK (scratch), $SCE_EVID (evidence), $SCE_WORK/ref/* (inputs).
# Export TMPDIR is set to $SCE_WORK/tmp so tools don't spill into /tmp.
set -euo pipefail

ticket="" evid="" keep=0
refs=()
while getopts "t:e:r:k" o; do
  case $o in
    t) ticket=$OPTARG ;;
    e) evid=$OPTARG ;;
    r) refs+=("$OPTARG") ;;
    k) keep=1 ;;
    *) echo "bad option" >&2; exit 2 ;;
  esac
done
shift $((OPTIND - 1))
[[ ${1:-} == "--" ]] && shift
[[ -n $ticket && $# -gt 0 ]] || { sed -n '2,25p' "$0" >&2; exit 2; }

stamp=$(date +%Y%m%d-%H%M%S)
evid=${evid:-$HOME/.local/state/$ticket-$stamp}
mkdir -p "$evid"
work=$(mktemp -d "/var/tmp/$ticket.XXXXXX")
mkdir -p "$work/tmp" "$work/ref"
export SCE_WORK=$work SCE_EVID=$evid TMPDIR=$work/tmp TMP=$work/tmp TEMP=$work/tmp

for r in "${refs[@]}"; do
  src=$(readlink -f "$r")
  dst="$work/ref/$(basename "$src")"
  if [[ -d $src ]]; then
    cp -al "$src" "$dst" 2>/dev/null || { rm -rf "$dst"; ln -s "$src" "$dst"; }
  else
    ln "$src" "$dst" 2>/dev/null || ln -s "$src" "$dst"
  fi
done

finish() {
  local rc=$?
  set +e
  echo "$rc" > "$evid/job.exit"
  date '+%F %T %z' > "$evid/job.end"
  ( cd "$work" && find . -path ./ref -prune -o -type f -size -5121k \
      \( -name '*.sha256' -o -name '*.log' -o -name '*.rpt' -o -name '*.txt' \
         -o -name '*.csv' -o -name '*.tsv' -o -name '*.md' -o -name '*.json' \
         -o -name '*.tcl' -o -name '*.sdc' -o -name '*.f' \) -print0 \
    | xargs -0 -r cp --parents -t "$evid/" )
  du -sh "$work" > "$evid/scratch-size.txt" 2>/dev/null
  ( cd "$evid" && find . -type f ! -name EVIDENCE.sha256 -print0 | sort -z \
      | xargs -0 -r sha256sum > EVIDENCE.sha256 )
  if (( keep )); then
    echo "kept scratch: $work" > "$evid/scratch-kept.txt"
  else
    rm -rf -- "$work"
  fi
  exit "$rc"
}
trap finish EXIT
trap 'exit 130' INT TERM

echo "work=$work evid=$evid" > "$evid/job.start"
date '+%F %T %z' >> "$evid/job.start"
printf '%q ' "$@" >> "$evid/job.start"; echo >> "$evid/job.start"
"$@" > >(tee "$work/run.log") 2>&1
