#!/bin/bash
# build.sh FACTSDIR FIGDIR OUTDIR -> OUTDIR/team055_report.pdf (pdflatex x2). FIGDIR: full_chip.png sram_zoom.png drc_result.png lvs_result.png
set -euo pipefail
h=$(cd "$(dirname "$0")" && pwd); f=$(readlink -f "$1"); g=$(readlink -m "$2"); mkdir -p "$3"; cd "$3"; cp "$h/team055_report.tex" "$f/facts.tex" .; ln -sfn "$g" fig
for i in 1 2; do pdflatex -interaction=nonstopmode -halt-on-error team055_report.tex > build.log 2>&1 || { tail -30 build.log; exit 1; }; done
echo "$PWD/team055_report.pdf pages=$(pdfinfo team055_report.pdf | awk '/^Pages/{print $2}') TBD=$(pdftotext team055_report.pdf - | grep -c TBD || true) overfull=$(grep -c '^Overfull' team055_report.log || true)"
