# eco.sh STEP BASE "SKEW list" [extra env...] : detached ECO round on host3 (v3 e9* settings)
st=$1; base=$2; sk=$3; shift 3; cd ~/.agent-worktrees/cvsd-final-sce-main/exp/o2/rows/eco; mkdir -p /var/tmp/v4/eco
env ECO=eco8_e1.tcl O3COLDS=0.050 O3COLD=1 O3CSTOP=999 O2NATN=30 O2CAP=24 O2RELOAD=1 O2SIBOTH=0.020 O2ROOMN=3 O2ROOMX=20 O2TGT=0.003 O2SIBLDFLOOR=0.005 O2FLOOR=0.010 O2DRIFT=0.003 O2HOLDFLOOR=0.110 O2SCR=0.0015 O2RELAX=1 "O2SKEWCELLSSIB=CLKINVX1 INVXL" "O2SKEW=$sk" "$@" setsid nohup bash -c "bash launch_e1b.sh $st $base > /var/tmp/v4/eco/$st.log 2>&1; echo rc=\$? > /var/tmp/v4/eco/$st.rc" >/dev/null 2>&1 </dev/null &
sleep 25; cat /var/tmp/v4/eco/$st.log; cat v232e1/$st/work v232e1/$st/env; free -g | sed -n 2p
