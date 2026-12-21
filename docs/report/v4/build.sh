#!/bin/bash
# build.sh [v2|v1] -> out/team055_report_<mode>.pdf (pdflatex x2, as the original)
# v1 = team055_report_v1.tex = submitted source (git report-draft c32e9375);
#      rebuilds text- and pixel-identical to the submitted PDF (sha 06966fcf).
# v2 = team055_report.tex (v23.2 edits; red [..] placeholders until the (B) seal)
set -euo pipefail
cd "$(dirname "$0")"
MODE=${1:-v2}
case $MODE in v2) SRC=team055_report;; v1) SRC=team055_report_v1;; *) echo "usage: $0 [v2|v1]"; exit 2;; esac
mkdir -p out
for i in 1 2; do
  pdflatex -interaction=nonstopmode -halt-on-error -output-directory=out \
    -jobname="team055_report_$MODE" "$SRC.tex" >out/build_$MODE.log 2>&1 || { tail -30 out/build_$MODE.log; exit 1; }
done
P=out/team055_report_$MODE.pdf
echo "$P pages=$(pdfinfo $P | awk '/^Pages/{print $2}') sha=$(sha256sum $P | cut -c1-16)"
grep -cE '^Overfull' out/team055_report_$MODE.log | sed 's/^/overfull boxes: /' || true
