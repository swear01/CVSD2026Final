# pack.sh STEP DBHOST PDF SPEC : v4 packages on host2:/var/tmp/v4/pack/out_STEP (same method as the v3 pack: mkapr.py + pack232.sh)
set -euo pipefail
S=$1; H=$2; PDF=$3; SPEC=$4; P=/var/tmp/v4/pack; M=~/.agent-worktrees/cvsd-final-sce-main; W=$(cat $M/exp/o2/rows/eco/v232e1/$S/work); mkdir -p $P; cd $P
if [ ! -d $P/apr_$S ]; then
 rsync -a host3:/var/tmp/v232e3.logs/mkapr.py $P/; ssh -o BatchMode=yes $H "mkdir -p $P"; rsync -a $P/mkapr.py $H:$P/; ssh -o BatchMode=yes $H "rm -rf $P/apr_$S; cd $P && python3 -I mkapr.py $W $P/apr_$S"
 [ $H = host2 ] || rsync -a $H:$P/apr_$S/ $P/apr_$S/
 tar xzf /var/tmp/main_v231/team055_final_v23.1_1600.tar.gz team055_final/05_POST/post_sim.f -O > $P/apr_$S/05_POST/post_sim.f
fi
mkdir -p dc; rsync -a host4:/var/tmp/v4/dc/bu31c35/02_SYN/Report/ dc/Report/; rsync -a host4:/var/tmp/v4/dc/bu31c35/02_SYN/Netlist/ dc/Netlist/
rm -rf $P/out_$S; B=/var/tmp/main_v231/team055_final_v23.1_1600.tar.gz
BASE=$B BASE_SHA=$(sha256sum $B | cut -d' ' -f1) RTL=${RTLF:-$HOME/.agent-worktrees/cvsd-final-sce-v4/01_RTL/SCE.v} SYN=$P/dc/Report GATE=$P/dc/Netlist APR=$P/apr_$S PDF=$PDF SPEC=$SPEC VER=4 OUT=$P/out_$S bash $M/flow/pack/pack232.sh
