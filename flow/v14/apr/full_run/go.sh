#!/bin/bash
umask 077; cd /var/tmp/v7host6/w142_q2 || exit 1; export TMPDIR=/var/tmp/v7host6/w142_q2/tmp; mkdir -p tmp out DBS; rm -f RC
. ./host.sh; . ./env.sh; echo "$(date '+%F %T') start $(hostname -s) w142_q2 q 72,70 PRESTS=0.060 long-net off" >> TIMES
nice -n 10 innovus $W -no_gui -overwrite -files apr_v7.tcl -log apr.log > apr.out 2>&1 < /dev/null; rc=$?; echo $rc > RC; echo "$(date '+%F %T') end rc $rc" >> TIMES; rm -f pid
