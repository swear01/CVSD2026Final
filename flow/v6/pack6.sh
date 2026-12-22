# pack6.sh STEP DBHOST PDF SPEC : v6 packages on host2:/var/tmp/v6sign/pack/out_STEP (dc/ = Report + Netlist of h54yu30c40)
set -euo pipefail
S=$1; H=$2; PDF=$3; SPEC=$4; P=/var/tmp/v6sign/pack; M=~/.agent-worktrees/cvsd-final-sce-main; W=$(cat $M/exp/o2/rows/eco/v232e1/$S/work); mkdir -p $P; cd $P
if [ ! -d $P/apr_$S ]; then
 rsync -a host3:/var/tmp/v232e3.logs/mkapr.py $P/; ssh -o BatchMode=yes $H "mkdir -p $P"; rsync -a $P/mkapr.py $H:$P/; ssh -o BatchMode=yes $H "rm -rf $P/apr_$S; cd $P && python3 -I mkapr.py $W $P/apr_$S"
 [ $H = host2 ] || rsync -a $H:$P/apr_$S/ $P/apr_$S/
 tar xzf /var/tmp/main_v231/team055_final_v23.1_1600.tar.gz team055_final/05_POST/post_sim.f -O > $P/apr_$S/05_POST/post_sim.f
fi
test -s dc/Report/SCE_syn.area && test -s dc/Netlist/SCE_syn.v
rm -rf $P/out_$S; B=/var/tmp/main_v231/team055_final_v23.1_1600.tar.gz
BASE=$B BASE_SHA=$(sha256sum $B | cut -d' ' -f1) RTL=${RTLF:?} SYN=$P/dc/Report GATE=$P/dc/Netlist APR=$P/apr_$S PDF=$PDF SPEC=$SPEC VER=6 OUT=$P/out_$S bash $M/flow/pack/pack232.sh
