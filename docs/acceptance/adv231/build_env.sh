#!/bin/bash
# usage: build_env.sh   (on host2) -> /var/tmp/adv231/env with RTL + post(+max) + post(+min) simv. Sources are read-only copies/symlinks of the sealed tar.
set -e
S=/var/tmp/arch.bypV/team055_final; E=/var/tmp/adv231/env; HERE=$(cd "$(dirname "$0")" && pwd)
mkdir -p $E/00_TB $E/01_RTL $E/05_POST $E/build
cp $HERE/tb_adv.sv $HERE/prefill_rtl.vh $HERE/prefill_gate.vh $E/00_TB/
cp $S/01_RTL/SCE.v $E/01_RTL/; ln -sf $S/05_POST/SCE_pr.v $S/05_POST/SCE_pr.sdf $E/05_POST/
ln -sfn /home/user/.local/state/sce356/ta3/1151_final/sram_1024x8_t13 $E/sram_1024x8_t13
sha256sum $S/01_RTL/SCE.v $S/05_POST/SCE_pr.v $S/05_POST/SCE_pr.sdf > $E/SRC.sha256
source /path/to/tools/vcs.sh cur >/dev/null 2>&1
LIB=/path/to/cell_library/Verilog/tsmc13_neg.v
cd $E/build
( vcs -full64 -sverilog +v2k +vcs +notimingcheck +incdir+$E/00_TB +define+PREFILL_RTL -y /path/to/tools/sim_ver +incdir+/path/to/tools/sim_ver +libext+.v+.sv+.vlib \
   $E/00_TB/tb_adv.sv $E/01_RTL/SCE.v $E/sram_1024x8_t13/sram_1024x8_t13.v -v $LIB -Mdir=csrc_rtl -o simv_rtl > comp_rtl.log 2>&1; echo rtl done $? ) &
for D in max min; do
 ( vcs -full64 -sverilog +v2k +vcs -diag=sdf:verbose +${D}delays -negdelay +neg_tchk +incdir+$E/00_TB +define+POST +define+PREFILL_GATE \
   $E/00_TB/tb_adv.sv $E/05_POST/SCE_pr.v $E/sram_1024x8_t13/sram_1024x8_t13.v -v $LIB -Mdir=csrc_post$D -o simv_post$D > comp_post$D.log 2>&1; echo post$D done $? ) &
done; wait
ls -l $E/build/simv_*
