#!/bin/bash
# autopr2.sh TAG... : strict gate (DONE = rc 0, viol 0, min slack >= 0, no self loop), then register and draw three seeds per netlist
cd /var/tmp/v5; H=(host1 host2 host4 host3); i=0; declare -A s
while :; do st=$(ssh host5 'bash /var/tmp/v5/dcstat.sh 2>/dev/null; cd /var/tmp/v5/dc; grep -H . */02_SYN/DONE'); left=0
 for t in "$@"; do [ -n "${s[$t]}" ] && continue; l=$(grep "^host5 $t DONE" <<<"$st"); [ -z "$l" ] && { left=1; continue; }; s[$t]=1
  if ! grep -q "^$t/02_SYN/DONE:rc 0$" <<<"$st" || [[ $l != *" viol 0 "* || $l == *SELFLOOP* || $l == *"min -"* ]]; then echo "$(date +%T) $t REJECT ${l#host5 }"; continue; fi
  h=${H[$((i%4))]}; i=$((i+1)); echo "$(date +%T) $t -> $h | ${l#host5 }"
  ssh $h "cd /var/tmp/v5; setsid nohup bash regdraw.sh '8685 8705 8650' -11.5 3 $t:host5 > pr_$t.log 2>&1 </dev/null &" 2>/dev/null; done
 [ $left = 0 ] && break; sleep 60; done
while :; do n=0; for t in "$@"; do for h in "${H[@]}"; do n=$((n+$(ssh $h "pgrep -fc '[r]egdraw.sh .* $t:host5'" 2>/dev/null))); done; done; [ $n = 0 ] && break; sleep 60; done
for t in "$@"; do for h in "${H[@]}"; do ssh $h "cat /var/tmp/v5/pr_$t.log 2>/dev/null" 2>/dev/null; done; done
