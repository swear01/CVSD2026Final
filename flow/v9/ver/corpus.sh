#!/bin/bash
# corpus.sh [IDS=6000]: pick a small set of images that covers every plan event seen in IDS fuzz images (v7/model/fuzz.cpp, two families) + $S/raw/*.raw,
# each event by QUOTA (default 3) images. Writes $S/corpus/*.raw, corpus.list (picked) and events.txt (event, number of images, picked).
here=$(cd "$(dirname "$(readlink -f "$0")")" && pwd); R=$(cd $here/../../.. && pwd); S=${SCRATCH:-/var/tmp/v7ver}; B=$S/build/corpus; mkdir -p $B $S/corpus; N=${IDS:-6000}
sed -e 's/^      w\[t\]--;/      w[t]--;ev_t=t;ev_f=zm[0];ev_g=zm[1];ev_so=so;/' -e 's/for(int h=0;h<2;h++)if(viol\[h\]){/for(int h=0;h<2;h++)if(viol[h]){ev_v|=1<<h;/' -e 's/^struct Sce{/static int ev_t,ev_f,ev_g,ev_so,ev_v,ev_c[2];\n&/' -e 's/^        if(bad)viol\[h\]=1;/        if(bad)ev_c[h]|=o==inn?(c!=q.M?1:2):(c<q.M?4:lw?8:16);\n&/' $R/v7/model/arch.cpp > $B/arch.cpp
grep -c 'ev_t=t\|ev_v|=\|bad)ev_c' $B/arch.cpp | grep -qx 3 || { echo "arch.cpp changed: fix the hooks in corpus.sh"; exit 1; }
sed 's/^int main(/int fuzz_main(/' $R/v7/model/fuzz.cpp > $B/fuzz.cpp; cp $here/corpus.cpp $B/
g++ -O2 -std=c++17 -w $B/corpus.cpp -o $B/corpus && g++ -O2 -std=c++17 -w $R/v7/model/fuzz.cpp -o $B/fuzz || exit 1
{ ls $S/raw/*.raw; seq 0 $((N*3/4)); seq 65536 $((65536+N/4)); } > $B/all; rm -f $B/ev.*
split -n r/${J:-24} $B/all $B/part.; for p in $B/part.*; do $B/corpus $p > $B/ev.${p##*.} & done; wait; rm $B/part.*
cat $B/ev.* | python3 -I -c '
import sys, collections
Q=int(sys.argv[1]); im={}; cnt=collections.Counter()
for l in sys.stdin:
    a=l.split(); im[a[0]]=set(a[1:]); cnt.update(im[a[0]])
need={e:min(Q,c) for e,c in cnt.items()}; pick=[]
while need:
    b=max(im,key=lambda i:(sum(1/min(cnt[e],9) for e in im[i] if e in need),i)); pick.append(b)
    for e in im.pop(b):
        if e in need:
            need[e]-=1
            if not need[e]: del need[e]
open(sys.argv[2]+"/corpus.list","w").write("\n".join(pick)+"\n")
open(sys.argv[2]+"/events.txt","w").write("".join(f"{e} {c}\n" for e,c in sorted(cnt.items())))
print(len(pick),"images picked,",len(cnt),"events")' ${QUOTA:-3} $S
rm -f $S/corpus/*.raw; while read x; do case $x in *.raw) cp $x $S/corpus/;; *) $B/fuzz $x > $S/corpus/f$x.raw;; esac; done < $S/corpus.list; ls $S/corpus | wc -l
