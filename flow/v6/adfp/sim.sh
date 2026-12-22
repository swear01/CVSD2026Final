# sim.sh STAGE [DIR with SCE_pr.v/.sdf, 05_POST only] : PAT0-5 with the official testbench and models; only PERIOD is set and FSDB dumping is off
R=$(cd "$(dirname "$0")/.." && pwd); sg=$1; src=${2:-$R/team055_final/$sg}
case $sg in 01_RTL) f=rtl_sim.f; P=10.0;; 03_GATE) f=gate_sim.f; P=2.60;; 05_POST) f=post_sim.f; P=1.600;; *) exit 2;; esac
W=$R/run/$sg${2:+_regen}; rm -rf "$W"; mkdir -p "$W/$sg"; cp -r "$R/kit/00_TB" "$W/"; ln -s "$R/kit/sram_1024x8_t13" "$W/"
sed -i "s/^\`define PERIOD .*/\`define PERIOD $P/" "$W/00_TB/testbench.sv"; cp "$src"/SCE* "$W/$sg/"; cd "$W/$sg"
sed 's#^+define+FSDB#// &#;s#^+fsdbon#// &#' "$R/team055_final/$sg/$f" > f
for p in 0 1 2 3 4 5; do mkdir p$p; vcs -full64 -q -f f +define+PAT$p -Mdir=p$p/csrc -o p$p/simv > p$p/comp.log 2>&1; ./p$p/simv > p$p/sim.log 2>&1
 echo "$sg${2:+ regen} T=$P PAT$p $(grep -E 'PASS!|FAIL!|Sim. Cycle|exceeded' p$p/sim.log | tr -s ' \n' ' ') tchk $(grep -c 'Timing violation' p$p/sim.log) sdferr $(grep -ciE 'SDF.*error' p$p/comp.log)"; done
