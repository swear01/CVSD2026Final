#!/bin/bash
# usage: [J=8] [ENGINE=...] [RTL=...|NETLIST/SDF/PERIOD] img_all.sh <dir-of-raws | list.txt | image.raw ...> [-s seams]   (default seams 32)
# Builds once, runs all images in parallel (J jobs, default 8) on this host, prints a per-image line and a summary.
. "$(dirname "$(readlink -f "$0")")/common.sh"
n=32; ins=(); while [ $# -gt 0 ]; do case $1 in -s) n=$2; shift 2;; *) ins+=("$1"); shift;; esac; done
[ ${#ins[@]} ] || { echo "usage: img_all.sh dir|list|files... [-s seams]"; exit 2; }
L=$(mktemp /var/tmp/v7/imgall.XXXXXX); trap 'rm -f $L $L.out' EXIT
for x in "${ins[@]}"; do if [ -d "$x" ]; then ls "$x"/*.raw; elif [[ $x == *.raw ]]; then echo "$x"; else cat "$x"; fi; done > $L
build_gold; build_img
s=$SECONDS; export n; me=$(dirname "$(readlink -f "$0")")/img_run.sh
xargs -a $L -P ${J:-8} -I{} bash -c "'$me' '{}' $n" > $L.out
sort $L.out | grep -v '^  dir' | awk '{print}' | grep -E 'FAIL' ; grep '^  dir' $L.out | head -20
awk '/PASS|FAIL/ && !/^  dir/ {t++; if($3=="PASS"){p++; split($4,a,"="); s+=a[2]; if(a[2]>mx)mx=a[2]} else f++}
 END{printf "SUMMARY images %d  PASS %d  FAIL %d  mean cycles %.1f  max %d  wall %ds\n", t,p,f,(p?s/p:0),mx,'$((0))'}' $L.out | sed "s/wall 0s/wall $((SECONDS-s))s/"
grep -q FAIL $L.out && exit 1 || exit 0
