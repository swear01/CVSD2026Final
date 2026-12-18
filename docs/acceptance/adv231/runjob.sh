#!/bin/bash
# usage: runjob.sh LAYER CASE TAG [ARGS or VAR=val ...]   (VAR=val -> exported env; others -> simv plusargs)
D=/home/user/.agent-worktrees/cvsd-final-sce-main/docs/acceptance/adv231
L=$1; C=$2; T=$3; shift 3; PA=()
for a in "$@"; do case $a in *=*) if [[ $a == +* ]]; then PA+=("$a"); else export "$a"; fi;; esac; done
exec $D/run_case.sh $L /var/tmp/adv231/cases/$C $T "${PA[@]}"
