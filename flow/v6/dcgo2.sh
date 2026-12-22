# dcgo2.sh RTL "TAG UNC GRP" ... : DC runs of an RTL variant in new directories, then the result watcher
cd /var/tmp/v5; r=$1; shift; cp -n $r dc/kit/; T=
for a in "$@"; do set -- $a; [ -e dc/$1 ] && { echo "$1 exists"; continue; }; setsid nohup bash dc/kit/dc.sh $1 $2 1.90 $3 $r > dc/$1.nohup 2>&1 </dev/null & T="$T ${a%% *}"; done
sleep 8; setsid nohup bash auto.sh $T > auto_$r.log 2>&1 </dev/null &
sleep 1; for t in $T; do echo "$t $(sha256sum dc/$t/01_RTL/SCE.v | cut -c1-10) $(grep -hE 'uncertainty -setup|critical_range' dc/$t/02_SYN/syn.tcl | tr '\n' ' ')"; done
