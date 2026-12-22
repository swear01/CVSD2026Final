# where.sh DRCDIR DBDIR TAG [rule] : name the cells around ICV DRC markers
R=~/.agent-worktrees/cvsd-final-sce-main/exp/v232/e3sign; o=/var/tmp/v4/sign/mk_$3; mkdir -p $o; bash $R/drc_marker.sh $1 $o ${4:-M1.S.3} >/dev/null 2>&1
python3 -I - $o/markers.txt <<P | sort -u > $o/box
import sys,ast
for l in open(sys.argv[1]):
    if l.strip():
        a=ast.literal_eval(l); print(min(a[0::2]),min(a[1::2]),max(a[0::2]),max(a[1::2]))
P
while read a b c e; do echo "## $a $b $c $e"; python3 -I $R/m1loc.py $2/out/geometry_final.def $2/library/lef/tsmc13fsg_8lm_cic.lef $a $b $c $e 0.6 | cut -c1-140 | head -${5:-24}; done < $o/box
