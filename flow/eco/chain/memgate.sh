#!/bin/bash
# O3 12/17: block until MemAvailable >= ${1:-85} GB for 5 min straight (one big LOOP of ours per host / earlyoom -m 5)
need=${1:-85}; ok=0
while [ $ok -lt 10 ]; do a=$(awk '/MemAvailable/{print int($2/1048576)}' /proc/meminfo); if [ $a -ge $need ]; then ok=$((ok+1)); else ok=0; fi; sleep 30; done
echo "$(date +%T) $(hostname -s) memgate ok $a GB >= $need"
