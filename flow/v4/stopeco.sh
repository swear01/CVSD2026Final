# stopeco.sh STEP : stop my own ECO round (processes whose cwd is its work dir, plus its launcher)
W=$(cat ~/.agent-worktrees/cvsd-final-sce-main/exp/o2/rows/eco/v232e1/$1/work); [ -n "$W" ] || exit 1
pkill -TERM -f "launch_e1b.sh $1 "; for p in $(ls /proc | grep -E '^[0-9]+$'); do [ "$(readlink /proc/$p/cwd 2>/dev/null)" = "$W" ] && [ "$(stat -c %U /proc/$p)" = "$USER" ] && k="$k $p"; done; [ -n "$k" ] && kill -TERM $k; for i in 1 2 3 4 5 6; do sleep 1; a=; for p in $k; do [ -d /proc/$p ] && a="$a $p"; done; [ -z "$a" ] && break; done; [ -n "$a" ] && kill -KILL $a; echo "stopped $1:$k"
