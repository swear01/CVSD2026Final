#!/bin/bash
# golden of the bench against (a) the six official patterns, images and seam columns, (b) tools/model/sce.py on N images (default 40)
here=$(cd "$(dirname "$(readlink -f "$0")")" && pwd); R=$(cd $here/../../.. && pwd); S=${SCRATCH:-/var/tmp/v7ver}; P=$R/00_TB/PATTERN; mkdir -p $S/build
g++ -O2 -std=c++17 -w $here/selftest.cpp -o $S/build/selftest || exit 1; rc=0
for x in 00:8 00:15 00:32 01:11 01:25 01:32; do i=${x%:*} n=${x#*:}; $S/build/selftest $P/IMG${i}_in.dat $n $P/IMG${i}_out_seam$n.dat $P/IMG${i}_seam$n.dat >/dev/null 2>&1 && echo "official IMG$i $n ok" || { echo "official IMG$i $n DIFFERS"; rc=1; }; done
cat > $S/build/sce_cmp.py <<'Y'
import sys,importlib.util,subprocess
sp=importlib.util.spec_from_file_location('sce',sys.argv[1]); m=importlib.util.module_from_spec(sp); sp.loader.exec_module(m)
fn,n=sys.argv[3],int(sys.argv[4]); px=list(open(fn,'rb').read()); o,_=m.carve(px,n)
sys.exit(0 if bytes(o)==subprocess.run([sys.argv[2],fn,str(n)],capture_output=True).stdout else 1)
Y
ls $S/raw/*.raw $S/corpus/*.raw 2>/dev/null | shuf -n ${1:-40} --random-source=<(yes) | awk '{print $1, 8+NR%25}' | xargs -P 16 -L1 bash -c 'python3 -I '$S/build/sce_cmp.py' '$R/tools/model/sce.py' '$S/build/selftest' $0 $1 || echo "sce.py DIFFERS $0 $1"' > $S/build/sce_cmp.log
[ -s $S/build/sce_cmp.log ] && { cat $S/build/sce_cmp.log; rc=1; } || echo "sce.py: ${1:-40} images ok"; exit $rc
