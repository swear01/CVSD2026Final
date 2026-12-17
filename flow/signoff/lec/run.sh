#!/bin/bash
cd /work
source /path/to/tools/formality.sh 2026.03 >/dev/null 2>&1
fm_shell -f fm.tcl > fm.out 2>&1
echo rc=$? > rc
