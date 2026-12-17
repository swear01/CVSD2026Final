#!/bin/bash
set -euo pipefail
a=$HOME/.local/state/r1540x/w1-exec/dbt100
f=$HOME/.local/state/r1540x/w1-exec/ocfq/unionkit
name=$1; density=$2
pl=$a/ds/${name}_${density#0.}${SFX:?}
if [[ "$name" == oc_unionhq* ]]; then bash "$HOME/.local/state/r1540x/w1-exec/ocfq/unionkit/wait_w1_host2.sh"; fi
exec 8>"/var/tmp/r1540_w1e_draw_start_$(id -u).lock"
flock -x 8
bash "$f/reserve_w3.sh"
bash "$SIHOME/run_one_pre_w3_g3r.sh" "$name" "$density" 8>&- &
child=$!
while kill -0 "$child" 2>/dev/null; do
  if [[ -s "$pl/location" ]]; then
    dir=$(cat "$pl/location")
    if (for pid in $(pgrep -x innovus || true); do readlink "/proc/$pid/cwd" || true; done) | grep -Fx "$dir" >/dev/null; then break; fi
  fi
  [[ ! -s "$pl/done" ]] || break
  sleep 2
done
flock -u 8
exec 8>&-
wait "$child"
