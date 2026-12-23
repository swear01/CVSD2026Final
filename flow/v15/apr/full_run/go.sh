#!/bin/bash
umask 077; cd /var/tmp/v7/apr/U_n2 || exit 1; export TMPDIR=/var/tmp/v7/apr/U_n2/tmp; mkdir -p tmp out DBS; rm -f RC
. ./host.sh; . ./env.sh; echo "$(date '+%F %T') start $(hostname -s) U_n2 76,74 B0 PRESTS=0.060" >> TIMES
nice -n 10 innovus $W -no_gui -overwrite -files apr_v7.tcl -log apr.log > apr.out 2>&1 < /dev/null; rc=$?; echo $rc > RC; echo "$(date '+%F %T') end rc $rc" >> TIMES; rm -f pid
