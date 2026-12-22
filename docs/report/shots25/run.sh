#!/bin/bash
cd /work
source /path/to/tools/innovus.sh >/dev/null 2>&1
Xvfb :77 -screen 0 1920x1440x24 >xvfb.log 2>&1 &
XP=$!
export DISPLAY=:77
sleep 2
innovus -files shot.tcl -log inn.log > inn.out 2>&1
echo rc=$? > rc
kill $XP
