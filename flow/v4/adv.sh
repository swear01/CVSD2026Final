# adv.sh TAG : 13 adversarial cases, post-layout 1.600 1 ps +maxdelays and RTL, on host2 (inputs from host5:/var/tmp/v4/pr/TAG)
A=/var/tmp/v4/adv_$1; rm -rf $A; mkdir -p $A/src/01_RTL $A/src/05_POST $A/kit; S=~/.agent-worktrees/cvsd-final-sce-main/docs/acceptance/adv231; cp $S/{tb_adv.sv,prefill_rtl.vh,prefill_gate.vh,build_env.sh,run_case.sh} $A/kit/
cp ~/.agent-worktrees/cvsd-final-sce-v4/01_RTL/SCE.v $A/src/01_RTL/; rsync -a host5:/var/tmp/v4/pr/$1/SCE_pr.v host5:/var/tmp/v4/pr/$1/SCE_pr.sdf $A/src/05_POST/; cd $A/kit
sed -i "s#/var/tmp/adv231/env#$A/env#" tb_adv.sv; sed -i -e "s#S=/var/tmp/arch.bypV/team055_final; E=/var/tmp/adv231/env#S=$A/src; E=$A/env#" -e "s/for D in max min/for D in max/" build_env.sh; sed -i -e "s#E=/var/tmp/adv231/env; R=/var/tmp/adv231/res#E=$A/env; R=$A/res#" -e "s#/var/tmp/adv231/run/#$A/run/#g" run_case.sh; sha256sum $A/src/*/*
bash build_env.sh || exit 1; C=/var/tmp/adv231/cases
X="X01_tbout_00ff_s31 X01_stall35 X02_tbout_55aa_s17 X03_checker1px_s32 X04_bank24_toggle_s32 X05_maxM_32385_s32 X06_switch_corridor_s32 X07_leftskip_killer_s32 X08_cz_wrap_killer_s29 X09_all_zero_s9 X10_all_ff_s13 X11_rand_00ff_s32 X12_rand_full_s23"
{ for c in $X; do echo "postmax $C/$c $c"; done; for c in $X; do echo "rtl $C/$c $c"; done; } | xargs -P 13 -L 1 bash $A/kit/run_case.sh
sort $A/res/summary.tsv
