D=/var/tmp/v6sign/mpw; rm -rf $D; mkdir -p $D; cd $D; cp -r /var/tmp/v6sign/pack/apr_t6_97/04_APR .; cp /var/tmp/v4/shot24/{pw,gr} .; cp ../mpw.tcl .
printf 'cd /work\nsource /path/to/tools/innovus.sh >/dev/null 2>&1\ninnovus -no_gui -files mpw.tcl -log inn.log > inn.out 2>&1\necho rc=$? > rc\n' > run.sh
docker run --rm -u $(id -u):$(id -g) -e HOME=/work -e USER=$USER -v $PWD/pw:/etc/passwd:ro -v $PWD/gr:/etc/group:ro -v $PWD:/work -v /apps:/apps:ro --network host --entrypoint /bin/bash eda-container /work/run.sh
cat rc; grep "^MPW\|ERROR" inn.out | head; for f in p*.rpt; do echo "== $f $(wc -l < $f)"; head -45 $f | cut -c1-150; done
