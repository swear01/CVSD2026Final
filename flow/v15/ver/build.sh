#!/bin/bash
# build.sh MODE -> prints the build directory (cached by content).  MODE: base | rnd (random initial registers and memories) | xprop | cov
#   RTL="files"     default: the modules reachable from SCE in v7/rtl (flip-flop frontier store preferred; PREFER="farray.v" picks another file on duplicates)
#   NETLIST=n.v [SDF=n.sdf]   gate level; without SDF zero-delay, timing checks off
here=$(cd "$(dirname "$(readlink -f "$0")")" && pwd); R=$(cd $here/../../.. && pwd); S=${SCRATCH:-/var/tmp/v7ver}; mode=${1:-base}
CB=$(ls -d /path/to/cell_library /path/to/cell_library 2>/dev/null | head -1); mkdir -p $S/build
if [ -n "$NETLIST" ]; then F=$(readlink -f "$NETLIST"); else F=${RTL:-$(python3 -I $here/rtlfiles.py $R/v7/rtl ${PREFER:-farray_ff.v})} || exit 2; F=$(for f in $F; do readlink -f $f; done); fi
[ -n "$F" ] || { echo "no RTL" >&2; exit 2; }
key=$({ echo "$mode $DEF $SDF $PERIOD $F"; cat $F $here/*.sv $here/*.vh $here/ver_dpi.cpp $here/build.sh $R/v7/model/arch.cpp; [ -z "$SDF" ] || md5sum $SDF; } | md5sum | cut -c1-12); D=$S/build/$mode.$key
C=; mkdir -p $D; exec 9>$D/lock; flock 9; [ -f $D/ok ] && { echo $D; exit 0; }
source /path/to/tools/vcs.sh cur >/dev/null 2>&1
fl="-full64 -sverilog +v2k -q -timescale=1ns/1ps +libext+.v +incdir+$D +incdir+$here -y /path/to/tools/sim_ver +incdir+/path/to/tools/sim_ver"; d=${DEF:-}
if [ -n "$NETLIST" ]; then python3 -I $here/gatemac.py $F > $D/gate_mac.vh || exit 2; d="$d +define+GATE"
  grep -qE '\bfwd_reg\b' $F && C="$C -DFWD=1"   # v7.2: forward first pass, the model compare must know it
  [ -n "$SDF" ] && d="$d +define+SDFF=\"$(readlink -f $SDF)\" +maxdelays -negdelay +neg_tchk -sdfretain" || fl="$fl +notimingcheck +delay_mode_zero"
else fl="$fl +notimingcheck"; all=$(cat $F); grep -qE '\+ 9\*r\) mod 24' <<<"$all" && C="$C -DROT=1"; grep -qwE 'reg +fwd;' <<<"$all" && C="$C -DFWD=1"; top=$(cat $(grep -lwE "module SCE" $F)); grep -qw vp <<<"$top" && x=p || x=4   # x: name suffix of the token that enters the DP
  has() { t=$1; shift; for w in "$@"; do grep -qw -- "$w" <<<"$top" || { echo "NOTE: internal check $t is off, no signal '$w' in the RTL (edit chk_int.vh)" >&2; return; }; done; d="$d +define+$t"; }
  grep -qw jqo <<<"$top" && has HASJQ jq jqs jqo
  if grep -qw fo1 <<<"$top"; then d="$d +define+FLAGQ"; QN='fo1 fo2 go1 go2 fpq gpq'; else QN='fo go'; fi; if grep -qw psl <<<"$top"; then has CHK_P av busy alo pend left tpu relq iss irw isl act; else has CHK_Q $QN fc gc fpush gpush fpop gpop ipush wrf wrg irow st; has CHK_C clash; fi; grep -qw flt <<<"$top" && has POPLATE flt glt rb ggr; grep -qw tarm <<<"$all" && has CHK_B kpf kpg zfk zgk scf scg btgo bdone; [ -n "$(grep -w st <<<"$top")" ] && d="$d +define+HASST"; grep -qE 'reg +\[1:0\] +ep;' <<<"$top" && has EP2 eh era; has CHK_W8 wcen wwen wa rv rh rsl rrow rec ep epop iev ev erd eh erow; [[ $d == *CHK_W8* ]] || exit 2; has CHK_R $QN fa ga frp grp_ iss irw isl v0 v1 v2 v3 v$x r0 r$x s0 s$x join$x shift cold irow islab indone; if grep -qwE 'flt|psl' <<<"$top"; then echo "NOTE: the check at the image SRAM port (CHK_I) is off for this queue type" >&2; else has CHK_I $QN icen iwen ia fa ga fm gm frp grp_ frr grr fpr gpr out; fi; if grep -qw jq <<<"$top"; then [[ $d == *CHK_R* ]] || { echo "join reads without CHK_R" >&2; exit 2; }; has CHK_J jq jqs jqo seq; [[ $d == *CHK_J* ]] || exit 2; fi; grep -qw vany <<<"$top" && has VANY vany rpl md_; has CHK_V dns btgo bdone md_ viol clrv js act dc zmf zmg; for q in nodp npp fwd g3; do grep -qw $q <<<"$top" && d="$d +define+HAS${q^^}"; done; has CHK_S v$x join$x s$x h$x
  d="$d +define+PV=v$x +define+PJ=join$x +define+PR=r$x +define+PS=s$x +define+PH=h$x"
  d="$d +define+MINGAP=${MINGAP:-$(grep -oE "start [0-9]+ cycles after" <<<"$all" | grep -oE "[0-9]+" | head -1 | grep . || echo 6)} +define+POPNOW=$(grep -qw fpr <<<"$top" && echo 1\'b0 || echo 1\'b1)"
  if grep -qw u_pf <<<"$all" && grep -qw u_pg <<<"$all"; then d="$d +define+PFRONT"; else echo "NOTE: pixel arrays u_pf / u_pg are not in the RTL, their compare is off (see mk_chk_p10.py)" >&2; fi
  if grep -qw u_mf <<<"$all" && grep -qw u_kg <<<"$all"; then d="$d +define+FRONT=u_SCE.u_dp +define+FMEM=$(grep -qE '\] *mem *\[' <<<"$(cat $(grep -lE 'module +farr' $F))" && echo mem || echo m)"; else echo "NOTE: frontier compare is off (no u_mf / u_kg)" >&2; fi
fi
case $mode in rnd) fl="$fl +vcs+initreg+random";; xprop) printf 'merge = tmerge;\ninstance { testbench.u_SCE } { xpropOn };\nmodule { sram_1024x8_t13 } { xpropOff };\n' > $D/x.cfg; fl="$fl -xprop=$D/x.cfg";; cov) echo '+tree testbench.u_SCE' > $D/cm.cfg; fl="$fl -cm line+cond+branch+fsm -cm_hier $D/cm.cfg -cm_dir $D/cov -cm_line contassign";; esac
python3 -I - $R/v7/model/arch.cpp $D/arch_t.cpp <<'P' || exit 3
import sys
s=open(sys.argv[1]).read(); a="assert(t>=0);"; assert s.count(a)==1, "arch.cpp changed: plan hook not found"
open(sys.argv[2],"w").write(s.replace(a,"if(TFORCE>=0&&TFORCE!=t){TDIFF++;t=TFORCE;}assert(t>=0&&t<NS&&w[t]>MINW);"))
P
# VCS leaves a block out of xprop if it calls a static function: an unknown `if` there silently counts as false. Work on a copy with automatic functions.
if [ $mode = xprop ] && [ -z "$NETLIST" ]; then mkdir -p $D/src; G=; for f in $F; do sed -E 's/\bfunction +(automatic +)?/function automatic /' $f > $D/src/$(basename $f); G="$G $D/src/$(basename $f)"; done; F=$G; fi
( cd $D && vcs $fl $d -Mdir=csrc -o simv $here/tb_ver.sv $F $R/sram_1024x8_t13/sram_1024x8_t13.v -v $CB/Verilog/tsmc13_neg.v $here/ver_dpi.cpp -CFLAGS "-O2 -std=c++17 -w -DARCH_T$C -I$D" > build.log 2>&1 ) || { echo "BUILD FAIL ($mode): $D/build.log" >&2; grep -A6 -m3 '^Error' $D/build.log >&2; exit 3; }
[ $mode = xprop ] && [ -f $D/xprop.log ] && grep ' NO ' $D/xprop.log | head -3 | sed 's/^/NOTE: not covered by xprop: /' >&2
touch $D/ok; echo $D
