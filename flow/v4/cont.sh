# cont.sh PREVSTEP NEWBASE : build a base dir from the last kept checkpoint of a stopped ECO round (fresh declarations log)
O=~/.agent-worktrees/cvsd-final-sce-main/exp/o2/rows/eco/v232e1/$1; W=$(cat $O/work); B=$(cat $O/base); L=$(ls -d $W/DBS/o2cur*.dat.dat | sort -V | tail -1)
mkdir -p $2/pkg/chk $2/out && cp -aL $L $2/pkg/final.dat && cp $B/pkg/chk/SCE_pr.v $2/pkg/chk/ && cp $B/out/geometry_final.def $2/out/ && cp $W/run.out $2/prior.out && echo "$L" > $2/origin && echo "base $2 from $L"
