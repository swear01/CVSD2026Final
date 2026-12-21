#!/bin/bash
# build.sh -> out/team055_report_v4.pdf (pdflatex x2)
set -euo pipefail
cd "$(dirname "$0")"; mkdir -p out
for i in 1 2; do
  pdflatex -interaction=nonstopmode -halt-on-error -output-directory=out -jobname=team055_report_v4 team055_report.tex >out/build.log 2>&1 || { tail -30 out/build.log; exit 1; }
done
P=out/team055_report_v4.pdf
echo "$P pages=$(pdfinfo $P | awk '/^Pages/{print $2}') sha=$(sha256sum $P | cut -c1-16)"
grep -cE '^Overfull' out/team055_report_v4.log | sed 's/^/overfull boxes: /' || true
