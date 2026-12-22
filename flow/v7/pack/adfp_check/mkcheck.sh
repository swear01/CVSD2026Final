#!/bin/bash
# mkcheck.sh TAG OUTDIR : v7check_TAG.tgz for check.sh. Contains the TA testbench and patterns and our scripts, no rule decks and no libraries.
set -euo pipefail
h=$(cd "$(dirname "$0")" && pwd); V=$(cd "$h/../.." && pwd); t=$1; o=$2; [ ! -e "$o" ] || { echo "$o exists"; exit 1; }; K=$o/chk_$t; mkdir -p $K/py $K/fix/pulse; A=${APRD:-$V/apr}; for f in apr_v7 $(grep -oE "source [a-z]+\.tcl" $A/apr_v7.tcl | sed "s/source //; s/\.tcl//" | sort -u); do cp $A/$f.tcl $K/fix/; done; cp $h/pulse.tcl $K/fix/pulse/
cp $h/{check,table,resume}.sh $h/decks.md5 $h/../adfp_run/result.sh $K/; cp -r $HOME/.local/state/sce356/ta3/1151_final/00_TB $K/; find $K -type l -delete
cp $V/apr/inputs/{lvs_sram,ports,gdsref,qn_audit}.py $V/../flow/signoff/phy/empty.py $HOME/cvsd_final_apr/a3-kit/sim/xnx_audit.py $h/../{clkcheck,loads,power}.py $K/py/
python3 - $V/apr/sim.sh $K/sim.sh <<'P'
import sys
s=open(sys.argv[1]).read()
for a,b in (('TA=$HOME/.local/state/sce356/ta3/1151_final','TA=$TAK'),('source /path/to/tools/vcs.sh cur >/dev/null 2>&1;','')):
    assert s.count(a)==1,a; s=s.replace(a,b)
open(sys.argv[2],'w').write(s)
P
python3 - $K/py/*.py <<'P'
import ast,sys
for f in sys.argv[1:]: ast.parse(open(f).read(),f,feature_version=(3,6))
P
for f in $K/*.sh; do bash -n $f; done
( cd $K; find . -type f ! -name MANIFEST.sha256 | LC_ALL=C sort | xargs sha256sum > MANIFEST.sha256 )
tar --sort=name --owner=0 --group=0 --numeric-owner -czf $o/v7check_$t.tgz -C $o chk_$t; (cd $o; sha256sum v7check_$t.tgz | tee v7check_$t.tgz.sha256; ls -l v7check_$t.tgz)
