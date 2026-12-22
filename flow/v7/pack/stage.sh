#!/bin/bash
# stage.sh FULL SIGN OUT : layout directory in the form cand.sh reads, from the backend's copy FULL (/var/tmp/v7/keep/<tag>_<period>_full) and his sign-off directory SIGN (/var/tmp/v7/sign/<tag>).
# FULL/sign holds only the summaries; cand.sh needs also the raw DRC / LVS results, the simulation logs and the equivalence MD5 list, so the summaries of both must be equal. Prints the DUTY line for cand.sh.
set -euo pipefail; K=$(readlink -f "$1"); S=$(readlink -f "$2"); [ ! -e "$3" ] || { echo "$3 exists"; exit 1; }
(cd "$K"; sha256sum -c --quiet SHA256SUMS); cmp "$K/sign/SUMMARY.txt" "$S/SUMMARY.txt"; cmp "$K/sign/sims.txt" "$S/sims.txt"; cmp "$K/sign/fm.log" "$S/fm/fm.log"
! grep -E '^FAIL' "$S/SUMMARY.txt" || { echo "sign-off has a FAIL"; exit 1; }
mkdir -p "$3"; O=$(readlink -f "$3"); mkdir "$O/apr" "$O/sign"; (cd "$K"; cp -rL $(ls | grep -vxE 'sign|SHA256SUMS') "$O/apr/")
(cd "$S"; cp -r --parents SUMMARY.txt sims.txt audit.txt drc/{SCE.RESULTS,summary.txt} lvs/{lvs_errors.txt,summary.txt} fm/{fm.log,MD5} "$O/sign/"; tar cf - --exclude=PATTERN --exclude=csrc --exclude='simv*' sim | tar xf - -C "$O/sign")
chmod -R u+w "$O"; (cd "$O"; find . -type f ! -name SHA256SUMS -print0 | LC_ALL=C sort -z | xargs -0 sha256sum > SHA256SUMS); chmod -R a-w "$O/apr" "$O/sign"
echo "DUTY=\"$(ls "$O"/apr/apr.out "$O"/apr/parent_*until_cts* 2>/dev/null | tr '\n' ' ')\" FM=$O/sign/fm/fm.log bash cand.sh $O <work>"
