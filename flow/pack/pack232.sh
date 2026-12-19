#!/bin/bash
# E2 12/20: submission packer for v23.2+ (generalizes pack231.sh). Builds both upload tars from a sealed full tree:
#   ADFP  cvsd_hw_team055_final_v$VER.tar.gz = full team055_final (spec p.30) minus 04_APR/Report/Q25_nooverlap.rpt
#                                              plus reports/team055_report.pdf (as the v1 ADFP upload bf1a7f95)
#   COOL  team055_final_v$VER.tar.gz          = 01_RTL/{SCE.v,rtl_sim.f} + reports/{design.spec,team055_report.pdf} (spec p.33)
# Inputs (env):
#   BASE  sealed full tar (team055_final/...), e.g. v23.1 /var/tmp/main_v231/team055_final_v23.1_1600.tar.gz  [required]
#   BASE_SHA  expected sha256 of BASE (optional, checked)
#   PDF   report PDF                                                                                          [required]
#   VER   version number k (default 2);  OUT  work/output dir (must not exist)                                [required]
#   optional overrides applied on top of BASE (for a front end that differs from the sealed tar):
#   RTL=<SCE.v>  SYN=<dir with SCE_syn.{area,timing_max,timing_min} or Report/ of them>  GATE=<dir with SCE_syn.{v,sdf}>
#   APR=<dir holding 04_APR/ and 05_POST/ (replaced wholesale)>  SPEC=<design.spec>
# Fails (exit 1) on: missing p.30 file, symlink, DC timing report not all MET, COOL/ADFP shared files differing.
set -euo pipefail
: "${BASE:?}" "${PDF:?}" "${OUT:?}"; VER=${VER:-2}
[ -e "$OUT" ] && { echo "OUT $OUT exists"; exit 1; }
[ -n "${BASE_SHA:-}" ] && echo "$BASE_SHA  $BASE" | sha256sum -c -
mkdir -p "$OUT"/{base,adfp,cool}; cd "$OUT"
tar xzf "$BASE" -C base; T=adfp/team055_final; cp -a base/team055_final adfp/
ov() { mkdir -p "$(dirname "$2")"; cp "$1" "$2"; echo "override $2 <- $1 $(sha256sum "$1" | cut -c1-12)"; }
[ -n "${RTL:-}" ] && ov "$RTL" $T/01_RTL/SCE.v
if [ -n "${SYN:-}" ]; then d=$SYN; [ -d "$SYN/Report" ] && d=$SYN/Report; for f in area timing_max timing_min; do ov "$d/SCE_syn.$f" $T/02_SYN/SCE_syn.$f; done; fi
[ -n "${GATE:-}" ] && { ov "$GATE/SCE_syn.v" $T/03_GATE/SCE_syn.v; ov "$GATE/SCE_syn.sdf" $T/03_GATE/SCE_syn.sdf; }
if [ -n "${APR:-}" ]; then rm -rf $T/04_APR $T/05_POST; cp -rL "$APR/04_APR" "$APR/05_POST" $T/; echo "override 04_APR 05_POST <- $APR"; fi
[ -n "${SPEC:-}" ] && ov "$SPEC" $T/reports/design.spec
rm -f $T/04_APR/Report/Q25_nooverlap.rpt; cp "$PDF" $T/reports/team055_report.pdf
# checks
fail() { echo "FAIL $*"; exit 1; }
for f in 01_RTL/SCE.v 01_RTL/rtl_sim.f 02_SYN/SCE_syn.area 02_SYN/SCE_syn.timing_min 02_SYN/SCE_syn.timing_max 03_GATE/SCE_syn.v \
  03_GATE/SCE_syn.sdf 03_GATE/gate_sim.f 04_APR/final 04_APR/final.dat 04_APR/Report/summaryReport.rpt 04_APR/Report/SCE_postRoute.summary \
  04_APR/Report/SCE_postRoute_hold.summary 04_APR/Report/SCE.geom.rpt 04_APR/Report/SCE.conn.rpt 04_APR/Report/SCE.antenna.rpt 04_APR/SCE.gds \
  05_POST/SCE_pr.v 05_POST/SCE_pr.sdf 05_POST/post_sim.f reports/design.spec reports/team055_report.pdf; do [ -e $T/$f ] || fail "missing $f"; done
[ -z "$(find $T -type l)" ] || fail "symlinks: $(find $T -type l | head -3)"
for v in max min; do r=$T/02_SYN/SCE_syn.timing_$v; grep -q VIOLATED $r && fail "DC timing_$v VIOLATED"; grep -q 'slack (MET)' $r || fail "DC timing_$v no MET"; done
mkdir -p cool/team055_final/01_RTL cool/team055_final/reports
cp -a $T/01_RTL/{SCE.v,rtl_sim.f} cool/team055_final/01_RTL/; cp -a $T/reports/{design.spec,team055_report.pdf} cool/team055_final/reports/
find adfp cool -type d -exec chmod 755 {} +; find adfp cool -type f -exec chmod 644 {} +
TF="--sort=name --owner=0 --group=0 --numeric-owner"
A=cvsd_hw_team055_final_v$VER.tar.gz; C=team055_final_v$VER.tar.gz
tar $TF -czf $A -C adfp team055_final; tar $TF -czf $C -C cool team055_final
# verify: round trip, manifests, COOL files == ADFP files, diff vs BASE
man() { (cd "$1" && find . -type f | sort | xargs sha256sum); }
for k in adfp:$A cool:$C; do n=${k%%:*}; rm -rf chk_$n; mkdir chk_$n; tar xzf ${k#*:} -C chk_$n; man chk_$n > $n.files.sha256; cmp <(man $n) $n.files.sha256 || fail "$n round trip"; done
grep -F -f <(cut -c67- cool.files.sha256) adfp.files.sha256 | cmp - cool.files.sha256 || fail "COOL files differ from ADFP copies"
man base > base.files.sha256
echo "== ADFP vs BASE (< base only/changed, > package only/changed):"; { diff base.files.sha256 adfp.files.sha256 || true; } | grep '^[<>]' || echo "  identical"
echo "== counts: adfp $(wc -l < adfp.files.sha256) files, cool $(wc -l < cool.files.sha256) files"
rm -rf chk_adfp chk_cool base
sha256sum $A $C | tee PKG.sha256; ls -l $A $C
