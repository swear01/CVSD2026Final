# chain.sh STEP : after an ECO export, start all post-layout tests (host5: PAT0-5 at 1 ps and 10 ps; host2: early-valid + 13 adversarial)
s=$1; E=~/.agent-worktrees/cvsd-final-sce-main/exp/o2/rows/eco/v232e1/$s; W=$(cat $E/work); b="ssh -o BatchMode=yes"
$b host3 "until grep -Fxq O3_TA_DONE $W/run.out || [ -s /var/tmp/v5/eco/$s.rc ]; do sleep 2; done; grep -Fxq O3_TA_DONE $W/run.out" || { echo "$s no export"; exit 1; }
for h in host5 host2; do $b $h "mkdir -p /var/tmp/v5/pr/$s /var/tmp/v5/post /var/tmp/v5/earlynl"; $b host3 "rsync -a $W/pkg/chk/SCE_pr.v $W/pkg/chk/SCE_pr.sdf $h:/var/tmp/v5/pr/$s/"; $b $h "sha256sum /var/tmp/v5/pr/$s/*"; done
$b host5 "cd /var/tmp/v5; for ts in 1ps 10ps; do setsid nohup bash post.sh /var/tmp/v5/pr/$s $s 1.6 '0 1 2 3 4 5' \$ts > post/${s}_1.6_\$ts.txt 2>&1 </dev/null & done"
$b host2 "cd /var/tmp/v5; setsid nohup bash early_nl.sh /var/tmp/v5/pr/$s $s 1.6 post > earlynl/${s}_post.txt 2>&1 </dev/null & setsid nohup bash adv.sh $s > adv_$s.txt 2>&1 </dev/null &"
echo "$s tests started"
