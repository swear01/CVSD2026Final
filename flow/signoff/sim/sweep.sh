#!/bin/bash
set -eo pipefail
cd "$(dirname "$0")"
e=$PWD
helpers=$PWD
p=${1:?PAT number required}
case $p in 0|2|5|7);;*) exit 2;;esac
ps=${2:?period in ps required}
if ! [[ $ps =~ ^[1-9][0-9]{2,5}$ ]] || (( ps%20 )); then
  echo 'A54 requires a positive multiple of 20 ps' >&2
  exit 2
fi
printf -v period '%d.%03d' "$((ps/1000))" "$((ps%1000))"
w=$(realpath "${3:?}")
tag=${4:?}
[[ $tag =~ ^[A-Za-z0-9][A-Za-z0-9_-]*$ ]] || exit 2
for f in "$w"/pkg/chk/SCE_pr.{v,sdf}; do test -s "$f"; done
ta=$HOME/.local/state/sce356/ta3/1151_final
orig=$ta/00_TB/testbench.sv
echo "28435f2a53de15d09fa99175a0af2c3cc33cbb9d61734de84c5f82988995ac5d  $orig" |sha256sum -c -
dest=${5:?}
design=${6:?}
mkdir -p "$dest/$tag"
dst=$dest/$tag/pat$p
mkdir "$dst"
d=$(mktemp -d "/tmp/a1sim_${tag}_p${p}.XXXXXXXX")
echo "$d" >"$dst/location"
echo "$w" >"$dst/source"
echo "$ps" >"$dst/period_ps"
mkdir "$d/00_TB" "$d/05_POST" "$d/tmp"
cd "$d"
export TMPDIR=$d/tmp
ln -s "$ta/00_TB/PATTERN" 00_TB/
ln -s "$ta/sram_1024x8_t13" .
cp "$w/pkg/chk/"SCE_pr.{v,sdf} 05_POST/
for ext in v sdf; do cmp "$w/pkg/chk/SCE_pr.$ext" "05_POST/SCE_pr.$ext"; done
args=()
if [[ $p == 7 ]];then
 orig=$HOME/.local/state/extra-hidden/hstb.sv
 echo "dd86948d32e40e22e1ef7652519c07f6ba475bdfb191623247789f10f336f953  $orig" | sha256sum -c -
 echo "7c8578f179346ce558cf5839e75d7fcb1884578ec4e1b338705771c94381539a  $HOME/.local/state/eco155/kit/cases307.txt" | sha256sum -c -
 read -r name in gold k < <(awk '$1=="Ap0lr_32"' "$HOME/.local/state/eco155/kit/cases307.txt")
 test "$k" = 32
 args=("+IN=$in" "+GOLD=$gold" "+SEAM=$k")
 echo "$name $in $gold $k" |tee "$dst/proxy.txt"
 sha256sum "$in" "$gold" > "$dst/proxy.sha256"
fi
sed -E 's/^(`define PERIOD +)10\.0/\1'"$period"'/;s/1ns\/10ps/1ns\/1ps/' "$orig" >00_TB/testbench.sv
grep -Fxq '`timescale 1ns/1ps' 00_TB/testbench.sv
test "$(awk '$2=="PERIOD" && $1=="`define" {print $3}' 00_TB/testbench.sv)" = "$period"
test "$(diff "$orig" 00_TB/testbench.sv |grep -c '^[<>]')" = 4
sed -e 's#/path/to/cell_library#/path/to/cell_library#' -e 's#^// \.\./sram_1024x8_t13/sram_1024x8_t13.v#../sram_1024x8_t13/sram_1024x8_t13.v#' "$ta/05_POST/post_sim.f" >05_POST/post_sim.f
cd 05_POST
trap 'rc=$?; echo $rc > "$dst/rc"; cp elab.log "$dst/" 2>/dev/null || :' EXIT
python3 -I "$helpers/sdf_receivers.py" SCE_pr.sdf "$dst/receivers.tsv"
python3 -I "$helpers/generate.py" "$dst/receivers.tsv" SCE_pr.v monitor.sv
# 4T + I_DELAY is the observed reset release. Keep the 1400 ps sample inside one cycle.
test "$ps" -gt 1400 || { echo "C14 sample needs T > 1400 ps" >&2; exit 2; }
sed -i 's/[$]time>7240/$time>'"$((4*ps+1000))"'/g' monitor.sv
grep -Fq '$time>'"$((4*ps+1000))" monitor.sv
cat >>monitor.sv <<'SV'
`timescale 1ps/1ps
module first_error;
always @(testbench.cycle_cnt) if(testbench.cycle_cnt==10) $display("W2_CYCLE10 t_ps=%0t",$time);
always @(testbench.error_cnt) if(testbench.error_cnt==1)
 $display("W2_MISMATCH t_ps=%0t word=%0d",$time,testbench.out_cnt);
endmodule
SV
sha256sum SCE_pr.v SCE_pr.sdf post_sim.f ../00_TB/testbench.sv monitor.sv ../sram_1024x8_t13/sram_1024x8_t13.v > "$dst/inputs.sha256"
source /path/to/tools/vcs.sh cur >/dev/null 2>&1
ulimit -c 0
echo "compiling PAT$p at $period ns"
nice -n 9 timeout -k 300 900 vcs -full64 -q -f post_sim.f +define+PAT"$p" monitor.sv -top testbench -top sce380_ap -top first_error -Mdir=csrc -o simv >elab.log 2>&1 || { tail -25 elab.log;exit 4; }
echo "running PAT$p"
nice -n 9 ./simv -no_save "${args[@]}" 2>&1 |python3 -B "$e/sweep_summary.py" --stream "$dst/sim.log" "$dst/counts.txt" "$period"
grep -E 'PASS!|FAIL!|Sim. Cycle|Runtime exceeded|W2_MISMATCH|W2_PROGRESS|\$finish at' "$dst/sim.log"|tail -9
cat "$dst/counts.txt"
if [[ -s sdfAnnotateInfo ]];then cp sdfAnnotateInfo "$dst/annotate.txt";fi
sha256sum --quiet -c "$dst/inputs.sha256"
python3 -I "$e/sweep_summary.py" "$dst" "$p" "$ps" "$design"
