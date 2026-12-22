set -e
S=t6_97; P=/var/tmp/v6sign/pack; W=/var/tmp/v232e1.t6_97.20RMT6yk; mkdir -p $P; cd $P
[ -d apr_$S ] || { ssh -o BatchMode=yes host3 "mkdir -p $P; cp /var/tmp/v232e3.logs/mkapr.py $P/; rm -rf $P/apr_$S; cd $P && python3 -I mkapr.py $W $P/apr_$S"; rsync -a host3:$P/apr_$S/ $P/apr_$S/; tar xzf /var/tmp/main_v231/team055_final_v23.1_1600.tar.gz team055_final/05_POST/post_sim.f -O > $P/apr_$S/05_POST/post_sim.f; }
D=/var/tmp/v6sign/shot26; rm -rf $D; mkdir -p $D; cd $D; cp -r $P/apr_$S/04_APR .; cp ~/.agent-worktrees/cvsd-final-sce-v4/docs/report/shots25/{run.sh,shot.tcl} .; cp /var/tmp/v4/shot24/{pw,gr} .
docker run --rm -u $(id -u):$(id -g) -e HOME=/work -e USER=$USER -v $PWD/pw:/etc/passwd:ro -v $PWD/gr:/etc/group:ro -v $PWD:/work -v /apps:/apps:ro --network host --entrypoint /bin/bash eda-container /work/run.sh
cat rc; ls -la *.png; cat box.txt | tail -5
