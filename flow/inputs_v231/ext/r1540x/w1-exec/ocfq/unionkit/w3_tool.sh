#!/bin/bash
set -euo pipefail
f=$HOME/.local/state/r1540x/w1-exec/ocfq/unionkit
# Yield spare capacity before locking so the accepted all-bank candidate can enter first.
if [[ $(hostname -s) == host2 && "$PWD" =~ r1540_w1e_dbt100_cts_oc_unionhq_86[58]_aims35 ]]; then
  a=$HOME/.local/state/r1540x/w1-exec/dbt100
  v=$a/oc_unionhq_allread_sr
  until [[ -s "$a/ds/oc_unionhq_allread_sr_868/location" ]]; do
    if [[ -s "$v/rc.xnx" ]] && grep -q '^SELFLOOP ' "$v/rc.xnx"; then break; fi
    read -r n cap < <(python3 -I "$f/slot_owners.py" $(pgrep -x innovus || true))
    if (( n+1 < cap )); then break; fi
    sleep 5
  done
fi
if [[ "$PWD" == /var/tmp/r1540_w1e_* ]]; then bash "$HOME/.local/state/r1540x/w1-exec/ocfq/unionkit/wait_w1_host2.sh"; fi
exec 8>"/var/tmp/r1540_w1e_draw_start_$(id -u).lock"
flock -x 8
bash "$f/reserve_w3.sh"
"$@" 8>&- &
worker=$!
while kill -0 "$worker" 2>/dev/null; do
  if (for p in $(pgrep -x innovus || true); do readlink "/proc/$p/cwd" || true; done) | grep -Fx "$PWD" >/dev/null; then break; fi
  sleep 2
done
flock -u 8
exec 8>&-
wait "$worker"
