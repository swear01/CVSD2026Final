#!/bin/bash
# pdflatex twice, output in build/ (not tracked)
set -e; cd "$(dirname "$0")"; mkdir -p build
for i in 1 2; do pdflatex -interaction=nonstopmode -halt-on-error -output-directory build team055_report.tex > build/build.log 2>&1 || { tail -30 build/build.log; exit 1; }; done
