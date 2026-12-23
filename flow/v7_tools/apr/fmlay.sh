#!/bin/bash
# fmlay.sh <reference netlist> <layout netlist> <tag> [ref md5]: Formality of a layout netlist against its synthesis netlist, on this host, nice 15. Result in /var/tmp/v7/fmlay/<tag>
set -e; here=$(cd "$(dirname "$0")" && pwd); D=/var/tmp/v7/fmlay/$3; [ -n "$3" ] || { sed -n 2p "$0"; exit 2; }; [ -e $D ] && { echo "$D exists"; exit 2; }
m=$(md5sum < "$1" | cut -d' ' -f1); [ -z "$4" ] || [ "$m" = "$4" ] || { echo "reference md5 $m, expected $4"; exit 1; }
mkdir -p $D; cp "$1" $D/ref.v; cp "$2" $D/imp.v; cp $here/fm.tcl $D/; for f in /var/tmp/v7/ovh/pl/kit/lib/slow.db /var/tmp/v7/be/lib/slow.db; do [ -e $f ] && cp -L $f $D/slow.db && break; done; [ -s $D/slow.db ] || { echo "no slow.db"; exit 1; }
cd $D; md5sum ref.v imp.v slow.db > MD5; printf 'set +u; source /path/to/tools/formality.sh cur; export SNPSLMD_QUEUE=true REF=ref.v IMP=imp.v OUT=fm; nice -n 15 fm_shell -f fm.tcl\n' > inside.sh
nice -n 15 /path/to/tools/docker-shell bash /work/inside.sh > fm.log 2>&1 || true
cat MD5; grep -E "^FM RESULT|Passing \(|Failing \(|Aborted|Unverified" fm.log | sort -u; echo "unmatched reference points: $(grep -cE '^ +Ref ' fm.unmatched) netlist: $(grep -cE '^ +Impl ' fm.unmatched)"
grep -q "^FM RESULT PASS" fm.log
