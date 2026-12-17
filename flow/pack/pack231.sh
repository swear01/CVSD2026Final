#!/bin/bash
# O3 12/18: v23.1 submission packages (O1 v22.1 method). ADFP = full tar minus Report/Q25_nooverlap.rpt; COOL = 01_RTL + reports/design.spec (+ team055_report.pdf TODO).
set -euo pipefail
SRC=/var/tmp/main_v231/team055_final_v23.1_1600.tar.gz; P=/var/tmp/pkg231
echo "ee4508ecb2d8fcf3a8a68f03c4433ace0448c3a1f937207810cc9c485608c39b  $SRC" | sha256sum -c -
rm -rf $P/src $P/adfp $P/cool; mkdir -p $P/src $P/adfp $P/cool; cd $P
tar xzf $SRC -C src
cp -a src/team055_final adfp/; rm adfp/team055_final/04_APR/Report/Q25_nooverlap.rpt
mkdir -p cool/team055_final/01_RTL cool/team055_final/reports
cp -a src/team055_final/01_RTL/{SCE.v,rtl_sim.f} cool/team055_final/01_RTL/
cp -a src/team055_final/reports/design.spec cool/team055_final/reports/
T="--sort=name --owner=0 --group=0 --numeric-owner"
tar $T -czf cvsd_hw_team055_final_v1.tar.gz -C adfp team055_final
tar $T -czf team055_final_v1.tar.gz -C cool team055_final
# verify: unpack each tar and compare file-for-file with the v23.1 source
for k in adfp:cvsd_hw_team055_final_v1 cool:team055_final_v1; do n=${k%%:*}; f=${k#*:}.tar.gz
  rm -rf chk_$n; mkdir chk_$n; tar xzf $f -C chk_$n
  (cd chk_$n && find . -type f | sort | xargs sha256sum) > $n.files.sha256
  (cd src && find . -type f | sort | xargs sha256sum) > src.files.sha256
  echo "== $n: files $(wc -l < $n.files.sha256); diff vs v23.1 source (< src only, > pkg only):"
  diff <(cat src.files.sha256) $n.files.sha256 | grep '^[<>]' || echo "  identical"
done
rm -rf chk_adfp chk_cool
sha256sum cvsd_hw_team055_final_v1.tar.gz team055_final_v1.tar.gz | tee PKG.sha256
ls -l *.tar.gz
