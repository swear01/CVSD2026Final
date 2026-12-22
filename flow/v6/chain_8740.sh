# after h54yu30c40:8740 routes on host1: forced TA export, then first ECO round s1_97 on host3
l=/var/tmp/v5/draw_h54yu30c40_8740_97.log; t=v5h54yu30c40_qf_8740r97lt15
until grep -qE '^O3 C96 .*(r2r|done=)' $l; do sleep 60; done
grep '^O3 C96' $l
grep -q '^O3 C96 .*r2r' $l || { echo chain_end noroute; exit 1; }
cd ~/.local/state/r1540x/w1-exec/dbt100
INNOVUS_CAP=5 bash ~/.agent-worktrees/cvsd-final-sce-main/exp/o3/c96kit/ta.sh v5h54yu30c40_qf 8740 97 c168si76r97 $t > /var/tmp/v5/ta_$t.log 2>&1; r=$?; tail -2 /var/tmp/v5/ta_$t.log
[ $r = 0 ] || { echo chain_end ta rc=$r; exit 1; }
d=$(ls -dt /var/tmp/o3c96_ta_$t.* | head -1)
ssh -n host3 "bash /var/tmp/v5/eco.sh s1_97 host1:$d '' O3COLD=0 O2CAP=24" | tail -1
until ssh -n host3 'test -f /var/tmp/v5/eco/s1_97.rc'; do sleep 120; done
echo chain_end eco
