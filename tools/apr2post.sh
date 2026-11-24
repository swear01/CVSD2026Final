#!/bin/bash
# [AH=apr-host] apr2post.sh RUN [OUT] : wait for $AH (default host6) b9/RUN/OUT/SCE.gds, summarise, copy netlist+SDF to host3
# ps_<RUN><OUT>, run post-sim PAT0-5 at the testbench PERIOD, print per-pattern timing-violation counts.
# Runs on the Mac (host6 and host3 cannot reach each other). Every wait has a timeout.
set -u
# Ship gate for PERIOD 1.791: PER=1.791 TSC=1ns/1ps DSUF=_ps (and TSC=1ns/100fs DSUF=_fs): the testbench copy's
# timescale, so a hidden-pattern TB at finer precision is checked too.
case ${TSC:-1ns/10ps} in 1ns/10ps|1ns/1ps|1ns/100fs) ;; *) echo "bad TSC='$TSC'"; exit 1;; esac
R=$1; O=${2:-out}; AH=${AH:-host6}; B=cvsd_final_apr/b9; D=ps_${R}${O}${DSUF:-}; T=$(mktemp -d)
export LC_ALL=C
case $AH in ''|-*|*[!A-Za-z0-9._@-]*) echo "bad AH='$AH' (hostname expected)"; exit 1;; esac
trap 'rm -rf "$T"' EXIT
PER=${PER:-1.80}; case $PER in [0-9].[0-9]|[0-9].[0-9][0-9]|[0-9].[0-9][0-9][0-9]) ;; *) echo "bad PER='$PER'"; exit 1;; esac
case $R/$O in -*|*/-*|*[!A-Za-z0-9._/-]*|*/*/*) echo "bad RUN/OUT='$R/$O'"; exit 1;; esac
# One multiplexed TCP connection per host: dozens of chains opening a fresh SSH session every 30 s looked like a
# brute-force scan and got this client's IP blocked by the NTU campus firewall (11-24).
ssh() { command ssh -o ControlMaster=auto -o "ControlPath=$HOME/.ssh/cm-%r@%h:%p" -o ControlPersist=30m "$@"; }; export -f ssh
q() { timeout "$1" ssh "$2" "$3" 2>/dev/null; }
for i in 1 2 3; do q 30 $AH true && break; [ $i = 3 ] && { echo "$R/$O: $AH unreachable"; exit 1; }; sleep 10; done
timeout 14400 bash -c "until [ \"\$(timeout 30 ssh $AH 'ls ~/$B/$R/$O/SCE.gds ~/$B/$R/out/FPGATE_FAIL 2>/dev/null | wc -l' 2>/dev/null)\" -ge 1 ]; do sleep 180; done" || { echo "$R/$O: no GDS"; exit 1; }
q 30 $AH "test -e ~/$B/$R/out/FPGATE_FAIL"; case $? in 0) echo "$R FPGATE FAIL"; exit 1;; 124|255) echo "$R/$O: $AH unreachable"; exit 1;; esac
sleep 20
q 120 $AH "cd ~/$B; OUT=$O bash x/aprsum2.sh $R"; case $? in 0) ;; 124|255) echo "$R/$O: aprsum2 timed out or $AH dropped, continuing";; *) echo "$R/$O: aprsum2 on $AH failed"; exit 1;; esac
q 120 host3 "cd ~/cvsd_final; test ! -e $D && mkdir -p $D/05_POST && cp -r ps_P180/00_TB ps_P180/sram_1024x8_t13 $D/ && cd ps_P180/05_POST && cp filt.awk ../../$D/05_POST/ && sed 's#ps_P180/#$D/#' run.sh > ../../$D/05_POST/run.sh && sed -i 's/^\`define PERIOD .*/\`define PERIOD    $PER/' ../../$D/00_TB/testbench.sv && sed -i 's#^\`timescale .*#\`timescale ${TSC:-1ns/10ps}#' ../../$D/00_TB/testbench.sv" || { echo "$D exists or setup failed"; exit 1; }
# TA post_sim.f (versioned in tools/; only the library path and the SRAM line differ from the TA copy)
q 60 host3 "cat > ~/cvsd_final/$D/05_POST/post_sim.f" < "$(dirname "$0")/post_sim_ta.f" || { echo "$D: post_sim.f copy failed"; exit 1; }
src=$(q 60 $AH "cd ~/$B/$R/$O; md5sum SCE_pr.v SCE_pr.sdf | cut -c1-32" | tr '\n' ' ')
for try in 1 2 3; do
  for f in SCE_pr.v SCE_pr.sdf; do q 600 $AH "gzip -c ~/$B/$R/$O/$f" > $T/$f.gz; done
  for f in SCE_pr.v SCE_pr.sdf; do q 600 host3 "gunzip -c > ~/cvsd_final/$D/05_POST/$f" < $T/$f.gz; done
  dst=$(q 60 host3 "cd ~/cvsd_final/$D/05_POST; md5sum SCE_pr.v SCE_pr.sdf | cut -c1-32" | tr '\n' ' ')
  [ "$src" = "$dst" ] && break
done
[ "$src" = "$dst" ] || { echo "md5 mismatch $src / $dst"; exit 1; }
# The TA post_sim.f (only SCE_pr.v + tsmc13_neg.v + SRAM; top section locked) has no ANTENNA model: drop the NanoRoute
# diode instances (no logic, no SDF delay arcs) exactly like saveNetlist -excludeCellInst ANTENNA would.
na=$(q 60 host3 "cd ~/cvsd_final/$D/05_POST && sed -i '/^[[:space:]]*ANTENNA\([[:space:]]\|$\)/d' SCE_pr.v && grep -c -E '^[[:space:]]*ANTENNA([[:space:]]|$)' SCE_pr.v")
[ "$na" = 0 ] || { echo "$D: ANTENNA strip failed (count '$na')"; exit 1; }
if ! out=$(timeout 300 ssh host3 "cd ~/cvsd_final/$D/05_POST; python3 - SCE_pr.v SCE_pr.sdf $(awk -v p=$PER 'BEGIN{print p/2}')" < "$(dirname "$0")/duty.py"); then
  echo "SRAM CLK low pulse: duty check failed"
elif [ -z "$out" ]; then echo "SRAM CLK low pulse: duty check produced no output"; fi
printf '%s\n' "$out" | sort -k7 -g | head -2 | awk -v m=${DUTYMIN:-0.887} 'NF {print "SRAM CLK low pulse", $1, $7, ($7 < m ? "FAIL (< " m ")" : "ok")}'
printf '%s\n' "$out" | awk -v m=${DUTYMIN:-0.887} 'NF && $7 < m {f=1} END {exit !f}' && { echo "skip post-sim (duty fail)"; rm -rf $T; exit 1; }
q 60 host3 "cd ~/cvsd_final/$D/05_POST; setsid nohup bash run.sh PAT0 PAT1 PAT2 PAT3 PAT4 PAT5 > run.out 2>&1 < /dev/null &"
timeout 3600 bash -c "until [ \"\$(timeout 30 ssh host3 'cat ~/cvsd_final/$D/05_POST/post_PAT*.log 2>/dev/null | grep -c TOTAL_TIMING' 2>/dev/null)\" = 6 ]; do sleep 60; done"
res=$(q 60 host3 "cd ~/cvsd_final/$D/05_POST; for p in 0 1 2 3 4 5; do echo \"PAT\$p \$(grep -m1 TOTAL_TIMING post_PAT\$p.log) \$(grep -m1 -o -E \"PAT[0-9] (PASS|FAIL)\" post_PAT\$p.log)\"; done")
printf '%s\n' "$res"
# clean = all six PASS banners and 0 timing violations (a missing banner = elaboration error or MAX_CYCLE timeout)
nt=$(printf '%s\n' "$res" | grep -c TOTAL_TIMING_VIOLATIONS)
[ "$nt" = 6 ] || { echo "$R/$O: post-sim summaries missing ($nt/6 read from host3)"; exit 1; }
ok=$(printf '%s\n' "$res" | awk '$2 == "TOTAL_TIMING_VIOLATIONS" && $3 == "0" && $5 == "PASS" {n++} END {print n+0}')
[ "$ok" = 6 ] || { echo "$R/$O: post-sim NOT clean ($ok/6)"; rm -rf $T; exit 1; }
# cycle counts (post-sim reads one less than RTL: PAT2+PAT5 = 98,941 at the deliverable) and SDF coverage
# (every "Cannot find instance" must be a stripped DIODE/ANTENNA; anything else is an unannotated cell)
cyc=$(q 60 host3 "cd ~/cvsd_final/$D/05_POST; for p in 0 1 2 3 4 5; do echo PAT\$p \$(grep -m1 -o 'Sim. Cycle: [0-9]*' post_PAT\$p.log | awk '{print \$3}') \$(grep -o 'Cannot find instance [^ ]*' post_PAT\$p.log | grep -vc 'DIODE\|ANTENNA'); done")
printf '%s\n' "$cyc" | awk '{print "cycles", $1, $2, "unannotated", $3}'
c25=$(printf '%s\n' "$cyc" | awk '$1=="PAT2"||$1=="PAT5"{s+=$2} END{print s+0}')
ua=$(printf '%s\n' "$cyc" | awk '{s+=$3} END{print s+0}')
[ "$c25" -gt 0 ] && [ "$c25" -le "${MAXC25:-98941}" ] || { echo "$R/$O: PAT2+PAT5 cycles $c25 > ${MAXC25:-98941} or unread"; exit 1; }
[ "$ua" = 0 ] || { echo "$R/$O: $ua SDF instances not annotated"; exit 1; }
echo "$R/$O: PAT2+PAT5 $c25 cycles, SDF fully annotated"
rm -rf $T
