#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
arm=$1; seed=$2; key=$arm$seed
case "$arm:$seed" in on:8650|on:8700|on:8720|a76:8650|a76:8700|a76:8710|a76:8720);;*) exit 2;;esac
[[ $(hostname -s) == host2 ]]
src=../$arm/runs/$seed
host=$(cat "$src/host")
case "$host" in host4|host3);; *) exit 3;;esac
tag=$(cat "$src/tag")
[[ "$tag" =~ ^oc_a1[a-z0-9_]+$ ]]
d=$HOME/.local/state/r1540x/w1-exec/dbt100/ds/$tag
w=$(mktemp -d "/tmp/a1ship_${key}.XXXXXXXX")
echo "$w" >runs/$key/work
mkdir "$w/DBS"
echo "AWAIT $host $tag"
ssh -n -o BatchMode=yes -o ServerAliveInterval=30 -o ServerAliveCountMax=8 "$host" "cd '$PWD' && /usr/bin/python3 -B after.py '$d'"
grep -Fxq route "$d/decision"
from=$(cat "$d/location")
[[ "$from" =~ ^/var/tmp/r1540_w1e_dbt100_cts_oc_a1[a-z0-9_]+\.[A-Za-z0-9]+$ ]]
echo "$host $from" >runs/$key/source
ssh -n -o BatchMode=yes -o ServerAliveInterval=30 -o ServerAliveCountMax=8 "$host" "cd '$from' && test -f DBS/pr_trim.dat/SCE.dbinfo && tar -chf - DBS/pr_trim.dat netlist.v instdump.txt qcap.tcl" |tar -xf - -C "$w"
for f in netlist.v instdump.txt qcap.tcl; do cmp "$w/$f" "../on/in/$seed/$f";done
(cd "$w";sha256sum instdump.txt qcap.tcl netlist.v DBS/pr_trim.dat/SCE.{route.gz,mode,dbinfo}) |tee runs/$key/input.sha256
