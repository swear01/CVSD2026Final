#!/bin/bash
# pdflatex twice, output in build/ (not tracked)
set -e; cd "$(dirname "$0")"; mkdir -p build
for i in 1 2; do pdflatex -interaction=nonstopmode -halt-on-error -output-directory build team055_report.tex > /dev/null; done
