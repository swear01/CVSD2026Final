#!/bin/bash
# cov.sh: line + condition + branch coverage of the RTL (corpus + random protocol runs), merged; prints the uncovered items of top.v and dp.v. J=6 by default.
here=$(cd "$(dirname "$(readlink -f "$0")")" && pwd); R=$(cd $here/../../.. && pwd); S=${SCRATCH:-/var/tmp/v7ver}; W=$S/run/cov.$(date +%m%d_%H%M%S); mkdir -p $W/rtl $W/new
for f in ${RTL:-$(python3 -I $here/rtlfiles.py $R/v7/rtl)}; do cp $f $W/rtl/; done; export RTL="$(echo $W/rtl/*)"
D=$($here/build.sh cov) || exit 1; python3 -I $here/mklist.py $S $R/00_TB/PATTERN ${SEED:-1} full $W; source /path/to/tools/vcs.sh cur >/dev/null 2>&1
split -n r/40 -a 3 $W/list.cov $W/part.cov.
for l in $W/part.cov.*; do echo "cd $W; $D/simv -no_save -cm line+cond+branch -cm_dir $W/${l##*.}.vdb -cm_name ${l##*.} +LIST=$l > ${l/part/log} 2>&1"; done | xargs -d '\n' -P ${J:-6} -I{} bash -c '{}'
python3 -I $here/report.py $W; cd $W && urg -full64 -dir $D/cov.vdb $W/*.vdb -format text -report $W/urg > urg.log 2>&1; ls $W/urg; echo "report: $W/urg (modinfo.txt)"; grep -A12 -i 'score' $W/urg/dashboard.txt | head -20
