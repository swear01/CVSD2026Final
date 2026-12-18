# ADV231 — v23.1 adversarial rerun (verification only)

Design: sealed v23.1 tar sha256 ee4508ec… (97 rows, declared 1.600 ns), extracted read-only at /var/tmp/arch.bypV/team055_final. Nothing modified, re-synthesized or re-sealed.

## Verdict
- Main set (official PAT0–5, X01–X12, X01_stall35, SEAM_NUM sweep 8..32, SRAM prefill modes, i_in_valid stalls): **173 / 173 PASS** (81 gate +maxdelays @ exact 1.600 ns, 1 ps timescale; 92 RTL @ 10 ns). Output == golden, cycles RTL == gate, **0 timing-check violations after reset** in every gate run.
- Official cycles: PAT0 18464, PAT1 24166, PAT2 42894, PAT3 24325, PAT4 40085, PAT5 47132 (match official goldens; RTL and gate equal).
- PAT7 NOT run (hidden IMG02 unavailable).
- No non-B1/B2 FAIL occurred, so no root-cause hunt was needed.
- Every gate run shows TCHK_TOTAL 2 (0 after reset): two known reset-time $setuphold at ~2.7 ns (`R_219`, `c6r_reg_0_`), before reset release (~7.4 ns). Same as audit.

## Testbench notes
- Uses TA TB v3 timing (I_DELAY = 1 ns: reset assert and all input changes 1 ns after posedge). The repo's 00_TB/testbench.sv is the older v1 (no I_DELAY, reset release races a posedge): gate PAT0 reads 18463 there. Rows `*_idly0` reproduce that (PASS, count −1, output correct).
- `tb_adv.sv` is plusarg driven (+IN +GOLD +SEAM +PER +IDLY +RSTD +PW +STALL +MAXCYC +PREFILL +SEED +TAG). A bug in my own TB (no #IDLY after a stall cycle → input hold violation) was found and fixed; it was never a DUT issue. Non-stall gate results from the earlier build are unaffected (the change touches only the stall branch); all stall runs were rerun on the rebuilt simv.
- X01–X12 images are regenerated from the issue text (gen_cases.py) with golden from tools/model/sce.py (reproduces all six official goldens, `--check`). Cycle counts therefore differ from the classmate's v20 numbers for some cases (X04, X06, X07, X08, X11, X12); X01, X02, X03, X05, X09, X10 match.
- tools/model/sce.py has a stale PAT path (tools/00_TB); gen_cases.py overrides it, the model is untouched.

## B1 / B2 known limitations (recorded, not gates)
- B1 `+mindelays` PAT0: TIMEOUT, TCHK_TOTAL 5,600,168 (SRAM $width + $setuphold(CLK,CEN)); same as audit. Official flow uses +maxdelays.
- B2 post_wait=0 (RTL, 10 ns): IMG00 s8 and X01 s31 both **TIMEOUT** (deadlock; DUT drops word 0 handshaken on the first edge after reset release). PW=1 PASS (18463 / 48841), PW=3 PASS (18465).
- B2 gate: with +IDLY=0.2 (all input delays 0.2 ns) PW=0 TIMEOUT for PAT0 and X01 (repro). With only the reset-assert phase moved (+RSTD=0.3, input delay 1 ns) PW=0 PASSes in gate (PAT0 18462, X01 48840), i.e. gate behaviour depends on the reset-release / first-data phase. PW=1 with IDLY=0.2 FAILed once for PAT0 (cycles 18462; small-I_DELAY regime, not analysed further; not a TA TB condition).

## Margin probe (record only)
+maxdelays at exact 1 ps periods: **1.595 and 1.590 break** (first violations are $setuphold on internal flops, e.g. msave_reg_0_ (144,-101), sR_r_reg_5__9_, mwr_reg_9__1_). 1.600 passes everything. Margin to 1.600 is < 5 ps.

## Scripts (docs/acceptance/adv231/)
gen_cases.py, tb_adv.sv, prefill_rtl.vh, prefill_gate.vh, build_env.sh, run_case.sh, runjob.sh, mk_table.py, summary.tsv

## Main table
| layer | case | seams | result | cycles | out err | tchk total | tchk after reset |
|---|---|---|---|---|---|---|---|
| postmax | PAT0 | 8 | PASS | 18464 | 0 | 2 | 0 |
| rtl | PAT0 | 8 | PASS | 18464 | 0 | 0 | 0 |
| postmax | PAT0_idly0 | 8 | PASS | 18463 | 0 | 1 | 0 |
| rtl | PAT0_idly0 | 8 | PASS | 18464 | 0 | 0 | 0 |
| postmax | PAT0_pf1 | 8 | PASS | 18464 | 0 | 2 | 0 |
| rtl | PAT0_pf1 | 8 | PASS | 18464 | 0 | 0 | 0 |
| postmax | PAT0_pf1st35 | 8 | PASS | 21895 | 0 | 2 | 0 |
| rtl | PAT0_pf1st35 | 8 | PASS | 21895 | 0 | 0 | 0 |
| postmax | PAT0_pf2 | 8 | PASS | 18464 | 0 | 2 | 0 |
| rtl | PAT0_pf2 | 8 | PASS | 18464 | 0 | 0 | 0 |
| postmax | PAT0_pf3 | 8 | PASS | 18464 | 0 | 2 | 0 |
| rtl | PAT0_pf3 | 8 | PASS | 18464 | 0 | 0 | 0 |
| postmax | PAT1 | 15 | PASS | 24166 | 0 | 2 | 0 |
| rtl | PAT1 | 15 | PASS | 24166 | 0 | 0 | 0 |
| postmax | PAT2 | 32 | PASS | 42894 | 0 | 2 | 0 |
| rtl | PAT2 | 32 | PASS | 42894 | 0 | 0 | 0 |
| postmax | PAT2_idly0 | 32 | PASS | 42893 | 0 | 1 | 0 |
| rtl | PAT2_idly0 | 32 | PASS | 42894 | 0 | 0 | 0 |
| postmax | PAT2_pf1 | 32 | PASS | 42894 | 0 | 2 | 0 |
| rtl | PAT2_pf1 | 32 | PASS | 42894 | 0 | 0 | 0 |
| postmax | PAT2_pf1st35 | 32 | PASS | 46325 | 0 | 2 | 0 |
| rtl | PAT2_pf1st35 | 32 | PASS | 46325 | 0 | 0 | 0 |
| postmax | PAT2_pf2 | 32 | PASS | 42894 | 0 | 2 | 0 |
| rtl | PAT2_pf2 | 32 | PASS | 42894 | 0 | 0 | 0 |
| postmax | PAT2_pf3 | 32 | PASS | 42894 | 0 | 2 | 0 |
| rtl | PAT2_pf3 | 32 | PASS | 42894 | 0 | 0 | 0 |
| postmax | PAT2_st20 | 32 | PASS | 44441 | 0 | 2 | 0 |
| rtl | PAT2_st20 | 32 | PASS | 44441 | 0 | 0 | 0 |
| postmax | PAT2_st5 | 32 | PASS | 43241 | 0 | 2 | 0 |
| rtl | PAT2_st5 | 32 | PASS | 43241 | 0 | 0 | 0 |
| postmax | PAT2_st50 | 32 | PASS | 49019 | 0 | 2 | 0 |
| rtl | PAT2_st50 | 32 | PASS | 49019 | 0 | 0 | 0 |
| postmax | PAT2_st80 | 32 | PASS | 66780 | 0 | 2 | 0 |
| rtl | PAT2_st80 | 32 | PASS | 66780 | 0 | 0 | 0 |
| postmax | PAT3 | 11 | PASS | 24325 | 0 | 2 | 0 |
| rtl | PAT3 | 11 | PASS | 24325 | 0 | 0 | 0 |
| postmax | PAT4 | 25 | PASS | 40085 | 0 | 2 | 0 |
| rtl | PAT4 | 25 | PASS | 40085 | 0 | 0 | 0 |
| postmax | PAT5 | 32 | PASS | 47132 | 0 | 2 | 0 |
| rtl | PAT5 | 32 | PASS | 47132 | 0 | 0 | 0 |
| postmax | PAT5_idly0 | 32 | PASS | 47131 | 0 | 1 | 0 |
| rtl | PAT5_idly0 | 32 | PASS | 47132 | 0 | 0 | 0 |
| postmax | PAT5_pf1 | 32 | PASS | 47132 | 0 | 2 | 0 |
| rtl | PAT5_pf1 | 32 | PASS | 47132 | 0 | 0 | 0 |
| postmax | PAT5_pf1st35 | 32 | PASS | 50563 | 0 | 2 | 0 |
| rtl | PAT5_pf1st35 | 32 | PASS | 50563 | 0 | 0 | 0 |
| postmax | PAT5_pf2 | 32 | PASS | 47132 | 0 | 2 | 0 |
| rtl | PAT5_pf2 | 32 | PASS | 47132 | 0 | 0 | 0 |
| postmax | PAT5_pf3 | 32 | PASS | 47132 | 0 | 2 | 0 |
| rtl | PAT5_pf3 | 32 | PASS | 47132 | 0 | 0 | 0 |
| postmax | SW_IMG00_s10 | 10 | PASS | 19929 | 0 | 2 | 0 |
| rtl | SW_IMG00_s10 | 10 | PASS | 19929 | 0 | 0 | 0 |
| postmax | SW_IMG00_s11 | 11 | PASS | 20973 | 0 | 2 | 0 |
| rtl | SW_IMG00_s11 | 11 | PASS | 20973 | 0 | 0 | 0 |
| postmax | SW_IMG00_s12 | 12 | PASS | 21647 | 0 | 2 | 0 |
| rtl | SW_IMG00_s12 | 12 | PASS | 21647 | 0 | 0 | 0 |
| postmax | SW_IMG00_s13 | 13 | PASS | 22468 | 0 | 2 | 0 |
| rtl | SW_IMG00_s13 | 13 | PASS | 22468 | 0 | 0 | 0 |
| postmax | SW_IMG00_s14 | 14 | PASS | 23130 | 0 | 2 | 0 |
| rtl | SW_IMG00_s14 | 14 | PASS | 23130 | 0 | 0 | 0 |
| rtl | SW_IMG00_s15 | 15 | PASS | 24166 | 0 | 0 | 0 |
| postmax | SW_IMG00_s16 | 16 | PASS | 25240 | 0 | 2 | 0 |
| rtl | SW_IMG00_s16 | 16 | PASS | 25240 | 0 | 0 | 0 |
| postmax | SW_IMG00_s17 | 17 | PASS | 26949 | 0 | 2 | 0 |
| rtl | SW_IMG00_s17 | 17 | PASS | 26949 | 0 | 0 | 0 |
| postmax | SW_IMG00_s18 | 18 | PASS | 27622 | 0 | 2 | 0 |
| rtl | SW_IMG00_s18 | 18 | PASS | 27622 | 0 | 0 | 0 |
| postmax | SW_IMG00_s19 | 19 | PASS | 28663 | 0 | 2 | 0 |
| rtl | SW_IMG00_s19 | 19 | PASS | 28663 | 0 | 0 | 0 |
| postmax | SW_IMG00_s20 | 20 | PASS | 29711 | 0 | 2 | 0 |
| rtl | SW_IMG00_s20 | 20 | PASS | 29711 | 0 | 0 | 0 |
| postmax | SW_IMG00_s21 | 21 | PASS | 31417 | 0 | 2 | 0 |
| rtl | SW_IMG00_s21 | 21 | PASS | 31417 | 0 | 0 | 0 |
| postmax | SW_IMG00_s22 | 22 | PASS | 32484 | 0 | 2 | 0 |
| rtl | SW_IMG00_s22 | 22 | PASS | 32484 | 0 | 0 | 0 |
| postmax | SW_IMG00_s23 | 23 | PASS | 33538 | 0 | 2 | 0 |
| rtl | SW_IMG00_s23 | 23 | PASS | 33538 | 0 | 0 | 0 |
| postmax | SW_IMG00_s24 | 24 | PASS | 34591 | 0 | 2 | 0 |
| rtl | SW_IMG00_s24 | 24 | PASS | 34591 | 0 | 0 | 0 |
| postmax | SW_IMG00_s25 | 25 | PASS | 36234 | 0 | 2 | 0 |
| rtl | SW_IMG00_s25 | 25 | PASS | 36234 | 0 | 0 | 0 |
| postmax | SW_IMG00_s26 | 26 | PASS | 37035 | 0 | 2 | 0 |
| rtl | SW_IMG00_s26 | 26 | PASS | 37035 | 0 | 0 | 0 |
| postmax | SW_IMG00_s27 | 27 | PASS | 37849 | 0 | 2 | 0 |
| rtl | SW_IMG00_s27 | 27 | PASS | 37849 | 0 | 0 | 0 |
| postmax | SW_IMG00_s28 | 28 | PASS | 38647 | 0 | 2 | 0 |
| rtl | SW_IMG00_s28 | 28 | PASS | 38647 | 0 | 0 | 0 |
| postmax | SW_IMG00_s29 | 29 | PASS | 40251 | 0 | 2 | 0 |
| rtl | SW_IMG00_s29 | 29 | PASS | 40251 | 0 | 0 | 0 |
| postmax | SW_IMG00_s30 | 30 | PASS | 41048 | 0 | 2 | 0 |
| rtl | SW_IMG00_s30 | 30 | PASS | 41048 | 0 | 0 | 0 |
| postmax | SW_IMG00_s31 | 31 | PASS | 41969 | 0 | 2 | 0 |
| rtl | SW_IMG00_s31 | 31 | PASS | 41969 | 0 | 0 | 0 |
| rtl | SW_IMG00_s32 | 32 | PASS | 42894 | 0 | 0 | 0 |
| rtl | SW_IMG00_s8 | 8 | PASS | 18464 | 0 | 0 | 0 |
| postmax | SW_IMG00_s9 | 9 | PASS | 19264 | 0 | 2 | 0 |
| rtl | SW_IMG00_s9 | 9 | PASS | 19264 | 0 | 0 | 0 |
| postmax | X01_stall35 | 31 | PASS | 52273 | 0 | 2 | 0 |
| rtl | X01_stall35 | 31 | PASS | 52273 | 0 | 0 | 0 |
| postmax | X01_tbout_00ff_s31 | 31 | PASS | 48842 | 0 | 2 | 0 |
| rtl | X01_tbout_00ff_s31 | 31 | PASS | 48842 | 0 | 0 | 0 |
| postmax | X01_tbout_00ff_s31_pf1 | 31 | PASS | 48842 | 0 | 2 | 0 |
| rtl | X01_tbout_00ff_s31_pf1 | 31 | PASS | 48842 | 0 | 0 | 0 |
| rtl | X01_tbout_00ff_s31_pf1st35 | 31 | PASS | 52273 | 0 | 0 | 0 |
| postmax | X01_tbout_00ff_s31_pf2 | 31 | PASS | 48842 | 0 | 2 | 0 |
| rtl | X01_tbout_00ff_s31_pf2 | 31 | PASS | 48842 | 0 | 0 | 0 |
| postmax | X01_tbout_00ff_s31_pf3 | 31 | PASS | 48842 | 0 | 2 | 0 |
| rtl | X01_tbout_00ff_s31_pf3 | 31 | PASS | 48842 | 0 | 0 | 0 |
| postmax | X02_tbout_55aa_s17 | 17 | PASS | 32573 | 0 | 2 | 0 |
| rtl | X02_tbout_55aa_s17 | 17 | PASS | 32573 | 0 | 0 | 0 |
| postmax | X03_checker1px_s32 | 32 | PASS | 49748 | 0 | 2 | 0 |
| rtl | X03_checker1px_s32 | 32 | PASS | 49748 | 0 | 0 | 0 |
| rtl | X03_checker1px_s32_pf1 | 32 | PASS | 49748 | 0 | 0 | 0 |
| rtl | X03_checker1px_s32_pf2 | 32 | PASS | 49748 | 0 | 0 | 0 |
| rtl | X03_checker1px_s32_pf3 | 32 | PASS | 49748 | 0 | 0 | 0 |
| postmax | X04_bank24_toggle_s32 | 32 | PASS | 47462 | 0 | 2 | 0 |
| rtl | X04_bank24_toggle_s32 | 32 | PASS | 47462 | 0 | 0 | 0 |
| postmax | X05_maxM_32385_s32 | 32 | PASS | 49793 | 0 | 2 | 0 |
| rtl | X05_maxM_32385_s32 | 32 | PASS | 49793 | 0 | 0 | 0 |
| postmax | X05_maxM_32385_s32_pf1 | 32 | PASS | 49793 | 0 | 2 | 0 |
| rtl | X05_maxM_32385_s32_pf1 | 32 | PASS | 49793 | 0 | 0 | 0 |
| postmax | X05_maxM_32385_s32_pf2 | 32 | PASS | 49793 | 0 | 2 | 0 |
| rtl | X05_maxM_32385_s32_pf2 | 32 | PASS | 49793 | 0 | 0 | 0 |
| postmax | X05_maxM_32385_s32_pf3 | 32 | PASS | 49793 | 0 | 2 | 0 |
| rtl | X05_maxM_32385_s32_pf3 | 32 | PASS | 49793 | 0 | 0 | 0 |
| postmax | X05_maxM_32385_s32_st20 | 32 | PASS | 51340 | 0 | 2 | 0 |
| rtl | X05_maxM_32385_s32_st20 | 32 | PASS | 51340 | 0 | 0 | 0 |
| postmax | X05_maxM_32385_s32_st5 | 32 | PASS | 50140 | 0 | 2 | 0 |
| rtl | X05_maxM_32385_s32_st5 | 32 | PASS | 50140 | 0 | 0 | 0 |
| postmax | X05_maxM_32385_s32_st50 | 32 | PASS | 55918 | 0 | 2 | 0 |
| rtl | X05_maxM_32385_s32_st50 | 32 | PASS | 55918 | 0 | 0 | 0 |
| postmax | X05_maxM_32385_s32_st80 | 32 | PASS | 73679 | 0 | 2 | 0 |
| rtl | X05_maxM_32385_s32_st80 | 32 | PASS | 73679 | 0 | 0 | 0 |
| postmax | X06_switch_corridor_s32 | 32 | PASS | 48148 | 0 | 2 | 0 |
| rtl | X06_switch_corridor_s32 | 32 | PASS | 48148 | 0 | 0 | 0 |
| postmax | X07_leftskip_killer_s32 | 32 | PASS | 49837 | 0 | 2 | 0 |
| rtl | X07_leftskip_killer_s32 | 32 | PASS | 49837 | 0 | 0 | 0 |
| rtl | X07_leftskip_killer_s32_pf1 | 32 | PASS | 49837 | 0 | 0 | 0 |
| rtl | X07_leftskip_killer_s32_pf2 | 32 | PASS | 49837 | 0 | 0 | 0 |
| rtl | X07_leftskip_killer_s32_pf3 | 32 | PASS | 49837 | 0 | 0 | 0 |
| postmax | X08_cz_wrap_killer_s29 | 29 | PASS | 44744 | 0 | 2 | 0 |
| rtl | X08_cz_wrap_killer_s29 | 29 | PASS | 44744 | 0 | 0 | 0 |
| postmax | X08_cz_wrap_killer_s29_st20 | 29 | PASS | 46291 | 0 | 2 | 0 |
| rtl | X08_cz_wrap_killer_s29_st20 | 29 | PASS | 46291 | 0 | 0 | 0 |
| postmax | X08_cz_wrap_killer_s29_st5 | 29 | PASS | 45091 | 0 | 2 | 0 |
| rtl | X08_cz_wrap_killer_s29_st5 | 29 | PASS | 45091 | 0 | 0 | 0 |
| postmax | X08_cz_wrap_killer_s29_st50 | 29 | PASS | 50869 | 0 | 2 | 0 |
| rtl | X08_cz_wrap_killer_s29_st50 | 29 | PASS | 50869 | 0 | 0 | 0 |
| postmax | X08_cz_wrap_killer_s29_st80 | 29 | PASS | 68630 | 0 | 2 | 0 |
| rtl | X08_cz_wrap_killer_s29_st80 | 29 | PASS | 68630 | 0 | 0 | 0 |
| postmax | X09_all_zero_s9 | 9 | PASS | 22379 | 0 | 2 | 0 |
| rtl | X09_all_zero_s9 | 9 | PASS | 22379 | 0 | 0 | 0 |
| postmax | X10_all_ff_s13 | 13 | PASS | 27539 | 0 | 2 | 0 |
| rtl | X10_all_ff_s13 | 13 | PASS | 27539 | 0 | 0 | 0 |
| postmax | X11_rand_00ff_s32 | 32 | PASS | 49150 | 0 | 2 | 0 |
| rtl | X11_rand_00ff_s32 | 32 | PASS | 49150 | 0 | 0 | 0 |
| postmax | X12_rand_full_s23 | 23 | PASS | 38657 | 0 | 2 | 0 |
| rtl | X12_rand_full_s23 | 23 | PASS | 38657 | 0 | 0 | 0 |
| postmax | X12_rand_full_s23_pf1 | 23 | PASS | 38657 | 0 | 2 | 0 |
| rtl | X12_rand_full_s23_pf1 | 23 | PASS | 38657 | 0 | 0 | 0 |
| rtl | X12_rand_full_s23_pf1st35 | 23 | PASS | 42088 | 0 | 0 | 0 |
| postmax | X12_rand_full_s23_pf2 | 23 | PASS | 38657 | 0 | 2 | 0 |
| rtl | X12_rand_full_s23_pf2 | 23 | PASS | 38657 | 0 | 0 | 0 |
| postmax | X12_rand_full_s23_pf3 | 23 | PASS | 38657 | 0 | 2 | 0 |
| rtl | X12_rand_full_s23_pf3 | 23 | PASS | 38657 | 0 | 0 | 0 |
| postmax | X12_rand_full_s23_st20 | 23 | PASS | 40204 | 0 | 2 | 0 |
| rtl | X12_rand_full_s23_st20 | 23 | PASS | 40204 | 0 | 0 | 0 |
| postmax | X12_rand_full_s23_st5 | 23 | PASS | 39004 | 0 | 2 | 0 |
| rtl | X12_rand_full_s23_st5 | 23 | PASS | 39004 | 0 | 0 | 0 |
| postmax | X12_rand_full_s23_st50 | 23 | PASS | 44782 | 0 | 2 | 0 |
| rtl | X12_rand_full_s23_st50 | 23 | PASS | 44782 | 0 | 0 | 0 |
| postmax | X12_rand_full_s23_st80 | 23 | PASS | 62543 | 0 | 2 | 0 |
| rtl | X12_rand_full_s23_st80 | 23 | PASS | 62543 | 0 | 0 | 0 |
## B1/B2
| layer | case | seams | result | cycles | out err | tchk total | tchk after reset |
|---|---|---|---|---|---|---|---|
| postmin | PAT0_min | 8 | TIMEOUT | 200000 | 0 | 5600168 | 5600028 |
| postmax | PAT0_pw0 | 8 | PASS | 18462 | 0 | 4 | 0 |
| rtl | PAT0_pw0 | 8 | TIMEOUT | 200000 | 0 | 0 | 0 |
| postmax | PAT0_pw1 | 8 | PASS | 18463 | 0 | 4 | 0 |
| rtl | PAT0_pw1 | 8 | PASS | 18463 | 0 | 0 | 0 |
| postmax | PAT0_pw2 | 8 | PASS | 18464 | 0 | 4 | 0 |
| rtl | PAT0_pw3 | 8 | PASS | 18465 | 0 | 0 | 0 |
| postmax | X01_tbout_00ff_s31_pw0 | 31 | PASS | 48840 | 0 | 4 | 0 |
| rtl | X01_tbout_00ff_s31_pw0 | 31 | TIMEOUT | 200000 | 0 | 0 | 0 |
| postmax | X01_tbout_00ff_s31_pw1 | 31 | PASS | 48841 | 0 | 4 | 0 |
| rtl | X01_tbout_00ff_s31_pw1 | 31 | PASS | 48841 | 0 | 0 | 0 |
## Margin
| layer | case | seams | result | cycles | out err | tchk total | tchk after reset |
|---|---|---|---|---|---|---|---|
| postmax | PAT0_m1.590 | ? | TIMEOUT | 400000 | 0 | 43 | 41 |
| postmax | PAT0_m1.595 | ? | FAIL | 18476 | 1377 | 1379 | 1377 |
| postmax | PAT2_m1.590 | ? | TIMEOUT | 400000 | 0 | 43 | 41 |
| postmax | PAT2_m1.595 | ? | TIMEOUT | 400000 | 0 | 105 | 103 |
| postmax | PAT5_m1.590 | ? | TIMEOUT | 400000 | 0 | 59 | 57 |
| postmax | PAT5_m1.595 | ? | TIMEOUT | 400000 | 0 | 7 | 5 |
| postmax | X01_tbout_00ff_s31_m1.590 | ? | PASS | 48842 | 0 | 2 | 0 |
| postmax | X01_tbout_00ff_s31_m1.595 | ? | PASS | 48873 | 0 | 2 | 0 |
| postmax | X03_checker1px_s32_m1.590 | ? | FAIL | 49748 | 127 | 705 | 703 |
| postmax | X03_checker1px_s32_m1.595 | ? | PASS | 49779 | 0 | 2 | 0 |
| postmax | X05_maxM_32385_s32_m1.590 | ? | FAIL | 49793 | 127 | 129 | 127 |
| postmax | X05_maxM_32385_s32_m1.595 | ? | PASS | 49824 | 0 | 2 | 0 |
| postmax | X07_leftskip_killer_s32_m1.590 | ? | TIMEOUT | 400000 | 0 | 53 | 51 |
| postmax | X07_leftskip_killer_s32_m1.595 | ? | FAIL | 49868 | 1192 | 1194 | 1192 |
| postmax | X12_rand_full_s23_m1.590 | ? | TIMEOUT | 400000 | 0 | 56 | 54 |
| postmax | X12_rand_full_s23_m1.595 | ? | FAIL | 38681 | 637 | 639 | 637 |