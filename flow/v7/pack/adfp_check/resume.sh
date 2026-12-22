#!/bin/bash
# resume.sh : continue an INTERRUPTED layout run made by start.sh from its last complete saved stage, in the same run directory with the same netlist, SDC files, settings and threads.
#   load the tools (cb), then in ~/v7runs:   env TAG=fb3 bash chk_fb3/resume.sh          only look, start nothing: env TAG=fb3 DRY=1 bash chk_fb3/resume.sh
#   FROM  auto (default: the stage after the last complete save) or one of: place cts ctsopt route post finish icvfix (icvfix also needs XY="x,y x,y")   THREADS default as in the interrupted run
#   Innovus output is appended to apr.out; result.txt ends with RUN_END as after a normal run.
set -uo pipefail
K=$(cd "$(dirname "$0")" && pwd -P); B=$(dirname "$K"); L=$B/.lock
die() { echo "NOT STARTED: $*"; exit 1; }
need() { case $1 in place) echo power;; cts) echo place;; ctsopt) echo cts;; route) echo ctsopt;; post) echo route;; finish|icvfix|antfix|lowfix) echo pr;; *) return 1;; esac; }
saves() { awk '/^#% Begin save design/{o=1;n="";next} o&&n==""&&match($0,/DBS\/[A-Za-z0-9_]+\.dat/){n=substr($0,RSTART+4,RLENGTH-8);delete g[n]} /^Generated self-contained design/{s=$4;sub(/\.dat$/,"",s);p=s;next} /^#% End save design/{if(o&&p!="")g[p]=1;o=0;p=""} END{for(x in g)print x}' "$R/apr.out"; }
whole() { local d=$R/DBS/$1.dat f; [ -s "$R/DBS/$1" ] && saves | grep -x "$1" > /dev/null || return 1
  for f in viewDefinition.tcl SCE.place.gz SCE.route.gz SCE.fp.gz SCE.globals; do [ -s "$d/$f" ] || return 1; done; [ -n "$(ls -A "$d/vbin" 2> /dev/null)" ] || return 1
  while IFS= read -r f; do [ "$(head -c2 "$f" | od -An -tx1 | tr -d ' \n')" != 1f8b ] || gzip -t "$f" 2> /dev/null || return 1; done < <(find "$d" -name '*.gz'); }  # some .gz files of Innovus are not gzip
if [ "${1:-}" != worker ]; then
  TAG=${TAG:-}; R=$B/$TAG; [ "$(basename "$B")" = v7runs ] || die "this script must be in a directory of v7runs"; [[ $TAG =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]] && [ -d "$R" ] || die "no run directory '$R'"
  l=$(grep -E ' layout FROM=fp ' "$R/TIMES" | tail -1); [ -n "$l" ] || die "$R/TIMES has no layout start line, the run was not made by start.sh"
  [ -z "${TEST_ONLY_PARALLEL:-}" ] && { x=$(ps -u "$(id -un)" -o pid=,comm= | grep -Ei 'innovus|dc_shell|common_shell|genus|icv|simv'); [ -z "$x" ] || die "this account already runs an EDA job here:"$'\n'"$x"; }
  if [ -e "$L" ]; then read -r h p t < "$L/owner"; if [ "$h" = "$(hostname)" ] && ! kill -0 "$p" 2> /dev/null; then echo "old lock of $t (its process is gone)"; else die "run $t is active (host $h, pid $p)"; fi; fi
  [ "$(cat "$R/RC" 2> /dev/null)" = 0 ] && [ -s "$R/out/SCE_pr.sdf" ] && grep -q '^V7 DONE' "$R/apr.out" && [[ ${FROM:-auto} != @(icvfix|antfix|lowfix) ]] && die "this run finished normally, nothing to resume"
  FROM=${FROM:-auto}; echo "complete saved stages: $(for s in power place cts ctsopt route pr; do whole $s && printf '%s ' $s; done)"
  if [ "$FROM" = auto ]; then for f in finish post route ctsopt cts place none; do [ $f = none ] && die "no complete saved stage: start again with start.sh and a new TAG"; whole "$(need $f)" && { FROM=$f; break; }; done; fi
  s=$(need "$FROM") || die "bad FROM '$FROM'"; whole "$s" || die "FROM=$FROM needs the saved stage '$s', which is missing or incomplete"
  [ "$FROM" != icvfix ] || [[ ${XY:-} =~ ^[0-9.]+,[0-9.]+(\ [0-9.]+,[0-9.]+)*$ ]] || die 'FROM=icvfix needs XY="x,y x,y"'
  KIT=${KIT:-$B/kit_$TAG}; cmp -s "$KIT/netlist.v" "$R/netlist.v" || die "netlist.v differs from $KIT/netlist.v"
  for f in "$KIT"/scripts/*.tcl; do cmp -s "$f" "$R/$(basename "$f")" || die "$(basename "$f") differs from the kit"; done
  [[ $FROM != antfix && $FROM != lowfix ]] || [ "$(grep -c "FROM in {.*$FROM" "$R/apr_v7.tcl")" -gt 0 ] || die "the scripts of this run do not know FROM=$FROM"
  o=$(echo "$l" | grep -oE ' OPTC=[0-9.]+' | cut -d= -f2); for x in apr:$o sign:2.90; do grep -qE "^set CYCLE ${x#*:} " "$R/SCE_${x%:*}.sdc" || die "SCE_${x%:*}.sdc has not CYCLE ${x#*:}"; done
  THREADS=${THREADS:-$(grep -oE ' threads [0-9]+' "$R/TIMES" | head -1 | awk '{print $2}')}; [[ $THREADS =~ ^[0-9]+$ ]] && [ "$THREADS" -ge 1 ] && [ "$THREADS" -le 16 ] || die "bad THREADS '$THREADS'"
  echo "resume $TAG FROM=$FROM (database DBS/$s), $THREADS threads, settings:${l#*FROM=fp}"; [ -z "${DRY:-}" ] || exit 0
  command -v innovus > /dev/null || die "innovus not found: load the course tools first (cb)"; [ "$(df -Pk "$B" | awk 'NR==2{print $4}')" -gt 5000000 ] || die "less than 5 GB free"
  rm -rf "$L"; mkdir "$L" || die lock; echo "$(hostname) $$ $TAG" > "$L/owner"; export TAG FROM THREADS XY=${XY:-} KNOBS="${l#*FROM=fp}"
  setsid nohup bash "$K/resume.sh" worker >> "$R/worker.log" 2>&1 < /dev/null &
  echo "started on $(hostname), pid $!. Look at: cat $R/result.txt"; exit 0
fi
W=$B/$TAG; cd "$W" || exit 1; echo "$(hostname) $$ $TAG" > "$L/owner"; T=$(mktemp -d "/var/tmp/v7_${TAG}_XXXX") || exit 1; export TMPDIR=$T; unset DISPLAY
trap 'rm -rf "$T"; grep -q " $TAG\$" "$L/owner" && rm -rf "$L"' EXIT; trap 'exit 143' TERM INT HUP
say() { echo "$(date '+%F %T') $*" >> TIMES; cat TIMES > result.txt; }
# settings of the interrupted run, one KEY=value at a time (a value may contain spaces); OPTC is already in the SDC file, STOP is not taken over
r=0; while IFS= read -r a; do n=${a%%=*}; v=${a#*=}; v=${v%"${v##*[! ]}"}; [[ $n =~ ^[A-Z0-9]+$ ]] && [ "$n" != STOP ] && [ "$n" != OPTC ] && { export "$n=$v"; r=$((r+1)); }; done < <(echo "$KNOBS" | sed -E 's/ ([A-Z0-9]+=)/\n\1/g')
[ -z "${RSTOP:-}" ] || export STOP=$RSTOP; [ -n "$XY" ] || unset XY
export NET=netlist.v CPUS=$THREADS FROM; rm -f RC; say "resume FROM=$FROM threads $THREADS, $r settings taken over, P=$P ROWS=$ROWS"
echo "V7 RESUME FROM=$FROM $(date '+%F %T')" >> apr.out; i=1; while [ -e apr_resume$i.log ]; do i=$((i+1)); done
nice -n 5 innovus -no_gui -overwrite -files apr_v7.tcl -log apr_resume$i.log >> apr.out 2>&1 < /dev/null; rc=$?; echo $rc > RC
say "layout end rc $rc"; bash "$K/result.sh" "$W" >> result.txt 2>&1
if [ "$(awk '/^V7 RESUME FROM=/{n=0} /^V7 SIGN /{n++} END{print n+0}' apr.out)" -gt 0 ] && [ -s out/SCE.gds ] && [ -d DBS/final.dat ] && [ -s out/SCE_pr.sdf ]; then
  D=v7back_$TAG; rm -rf "${D:?}" "$D.tgz.part"; mkdir "$D" && cp -rL --parents DBS/final DBS/final.dat DBS/pr DBS/pr.dat out netlist.v apr.out apr*.log TIMES RC result.txt SCE_apr.sdc SCE_sign.sdc scripts "$D/" 2>> worker.log
  tar -czf "$D.tgz.part" "$D" && mv "$D.tgz.part" "$D.tgz" && rm -rf "${D:?}" && sha256sum "$D.tgz" > "$D.tgz.sha256"; { echo "bring back: $W/$D.tgz $(stat -c %s "$D.tgz") bytes"; cat "$D.tgz.sha256"; } >> result.txt
  rm -rf DBS/{power,place,cts,ctsopt,route,pr_best}{,.dat}; fi
echo "RUN_END $(date '+%F %T')" >> result.txt
