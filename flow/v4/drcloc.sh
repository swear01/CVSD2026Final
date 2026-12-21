# drcloc.sh CANDDIR(with pkg/chk/SCE.gds) DBDIR TAG [rule] : rerun ICV DRC keeping its database, then name the cells
o=/var/tmp/v4/sign/drcl_$3; rm -rf $o; mkdir -p $o
bash ~/.agent-worktrees/cvsd-final-sce-main/exp/v232/e3sign/phy/run.sh drc $1 $o > $o/log 2>&1
bash /var/tmp/v4/where.sh $(cat $o/drc/location)/drc $2 $3 $4
