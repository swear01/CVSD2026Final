#!/bin/bash
# pdflatex twice, output in build/ (not tracked)
set -e; cd "$(dirname "$0")"; mkdir -p build; rm -f build/team055_report.pdf
command -v pdflatex > /dev/null || { echo "pdflatex not found in PATH" >&2; exit 1; }
for i in 1 2; do pdflatex -interaction=nonstopmode -halt-on-error -output-directory build team055_report.tex > build/build_pass$i.log 2>&1 || { echo "pdflatex pass $i failed, see build/build_pass$i.log" >&2; tail -30 build/build_pass$i.log; exit 1; }; done
