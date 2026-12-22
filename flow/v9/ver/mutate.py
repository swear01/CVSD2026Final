"""mutate.py RTLDIR OUT: one mutated copy of the RTL per line of the table; a mutation whose pattern is not found (RTL changed) is reported and skipped."""
import os, shutil, sys
M = [  # name, file, old, new
 # removal, queues, scheduling
 ('q_mask_edge', 'top.v', "(i <= wl2) & ~", "(i < wl2) & ~"), ('last_deleted', 'top.v', "(ap[4:0] == wtop)", "(ap[4:0] == wtop - 5'd1)"), ('clash_off', 'top.v', "wire clash = cl[frp][grp_];", "wire clash = 1'b0;"),
 ('minqueue', 'top.v', "{1'b0, kf} <= (fpq ? 3'd3 : 3'd2)", "{1'b0, kf} <= 3'd3"), ('minqueue_g', 'top.v', "{1'b0, kg} <= (gpq ? 3'd3 : 3'd2)", "{1'b0, kg} <= 3'd3"), ('spacing', 'top.v', "tmf <= 3'd5;", "tmf <= 3'd4;"), ('spacing_g', 'top.v', "tmg <= 3'd5;", "tmg <= 3'd4;"),
 ('edge_wait', 'top.v', "~ghv & ~epend & (tmf == 0)", "~ghv & (tmf == 0)"), ('cold_ahead', 'top.v', "irow > {1'b0, nf}", "irow >= {1'b0, nf}"), ('cold_ghv', 'top.v', "~fhv & ~ghv & ~epend & (tmf", "~fhv & ~epend & (tmf"), ('cold_igrp', 'top.v', "(indone | igrp == 3'd1)", "1'b1"),
 ('seam_count', 'top.v', "nodp <= so & ~gfw", "nodp <= so"), ('wall_rd_idx', 'top.v', "3'd4 + s0[2:1]", "3'd5 + s0[2:1]"), ('rel_off', 'top.v', "(nodp | rg3)", "nodp"), ('out_stall', 'top.v', "fc != 2'd3", "1'b1"),
 ('nodp_room', 'top.v', "wire bok = ~nodp |", "wire bok = 1'b1 | ~nodp |"), ('wall_merge', 'dp.v', "wl8 ? r8[13:0] :", "1'b0 ? r8[13:0] :"), ('join_sum', 'dp.v', "(mgr[i] & {14{j6}})", "14'd0"), ('rst_reg', 'top.v', "wire rst = i_rst;", "reg rst; always @(posedge clk) rst <= i_rst;"), ('pop_ptr', 'top.v', "wire rdp = (out | ltv) ? frp : frr,", "wire rdp = frp,"), ('pop_iss', 'top.v', "wfree = ~iss & ~out", "wfree = ~ov_ & ~out"), ('evw_cold', 'top.v', "ev & ~cold", "ev"),
 # violations, replay, join abort
 ('bug7', 'top.v', "wup <= ~rst & st", "wup <= st"), ('bug4', 'top.v', "btgo & (st[2] | st[1])", "btgo & (st != 3'd0)"), ('bug6', 'top.v', "btgo & (st[2] | st[1])", "btgo & (st != 3'd1)"), ('bug5', 'bt.v', "if (both & slow) begin v0 <= 0;", "if (1'b0) begin v0 <= 0;"),
 # writes beside reads
 ('fit_f', 'top.v', "flt = ltv & fok & ff[frp]", "flt = ltv & fok"), ('fit_g', 'top.v', "glt = ltv & gok & gf[grp_]", "glt = ltv & gok"), ('fit_new', 'top.v', "wrf & ~|(rbn & wmp) : ~|(rbn & fm[0])", "wrf : ~|(rbn & fm[0])"), ('fit_stale', 'top.v', "wrg & ~|(rbn & wmg) : ~|(rbn & gm1)", "~|(rbn & gm1) : ~|(rbn & gm1)"),
 ('rb_empty', 'top.v', "rbn & {24{iss}}", "rbn"), ('clash_new', 'top.v', "|(wmp & gm1), |(wmp & gm0)", "|(wmp & gm0), |(wmp & gm1)"), ('late_bank', 'top.v', "ltv ? {24{gok}} & ggr : ugr", "ugr"),
 ('clash_new3', 'top.v', "|(wf3 & g31), |(wf3 & g30)", "|(wf3 & g30), |(wf3 & g31)"), ('clash_newg', 'top.v', "ipush | |(wg3 & f30)", "ipush"), ('wallq_limit', 'top.v', "(wfn < 4'd3)", "1'b1"), ('icen_group', 'top.v', "(fpr & fm[frr][g]) | (gpr & gm[grr][23-g]));", "fpr | (gpr & gm[grr][23-g]));"),
 ('edge_last2', 'top.v', "ap[4:0] == wtop | ap[4:0] == wtm", "ap[4:0] == wtop"), ('edge_half', 'top.v', "wire eh = ~ep[0];", "wire eh = ep[1];"), ('dns_burst', 'top.v', "~(dns & bv)", "1'b1"), ('low_bits', 'dp.v', "sel_u = ~(fl6[g] | fr6[g]) & (fu6[g] | (~lu & ~ru))", "sel_u = ~(fl6[g] | fr6[g])"),
 # paths traced ahead, sticky window
 ('dirty_off', 'bt.v', "commit & |(zone &", "1'b0 & |(zone &"), ('match_dir', 'bt.v', "ko == {ks,kl,kd}", "ko[9:2] == {ks,kl}"), ('wdec_off', 'bt.v', "{4'd0, wdec & (t==i[2:0])}", "5'd0"), ('bpv_keep', 'bt.v', "if (chk & slow & ~hit) bpv[{ch,cn}] <= 0;", ""), ('pvh_off', 'bt.v', "~v5 & ~pvh", "~v5"), ('zone_ahead', 'bt.v', "(tz[1] & {4{hit & ~slow &  ch}})", "4'd0"), ('ov_replay', 'bt.v', "jo <= 0; ov <= 0; om <= 0;", "jo <= 0; om <= 0;"), ('done_early', 'top.v', "S_BT: if (bdone & ~btgo)", "S_BT: if (bdone)"),
 ('sticky_far', 'top.v', "(scf != 0) & |(zf & stf)", "(scf != 0)"), ('sticky_s0', 'top.v', "fsl(zfk)", "fsl(zf)"), ('meet_viol', 'top.v', "if (md_ & ~vany)", "if (md_)"), ('replay_idle', 'top.v', "& |viol & idle & ~rpl", "& |viol & ~rpl"),
 ('replay_early', 'top.v', "(st == S_JOIN & js[2] & (js[1] | js[0]))", "(st == S_JOIN)"), ('rpl_twice', 'top.v', "& idle & ~rpl;", "& idle;"), ('wne_stuck', 'top.v', "(wne & ~wpop)", "wne"), ('wne_early', 'top.v', "rv | (|wfn[3:1]) |", "(|wfn[3:1]) |"), ('sl1_off', 'top.v', "sl1 <= seam == 6'd1", "sl1 <= seam == 6'd2"), ('wup_late', 'top.v', "wup <= st == S_DRN & dc == 4'd2 & shift", "wup <= st == S_DRN & dc == 4'd3 & shift"), ('wrd_f0', 'top.v', "(s0 == 3'd7 & ~f00)", "(s0 == 3'd7 & ~f01)"), ('out_rem3', 'top.v', "wl3 - {3'd0, 1'b1, sh3}", "wl3 - {3'd0, 1'b1, 1'b0}"), ('out_hle4', 'top.v', "hle4 <= rem4[4:3] == 0 & (~rem4[2] | rem4[1:0] == 0)", "hle4 <= rem4[4:3] == 0 & ~rem4[2]"), ('dend_early', 'top.v', "dc == 4'd4)", "dc == 4'd3)"), ('hit_next', 'top.v', "hit2 <= apn[7:5] == s1", "hit2 <= ap[7:5] == s1"), ('replay_F_only', 'top.v', "act <= {vg, vf};", "act <= {1'b0, 1'b1};"),
 ('replay_swap', 'top.v', "(zmf >> 1 & {4{viol[0]}}) | (zmf << 1 & {4{viol[1]}})", "(zmf >> 1 & {4{viol[1]}}) | (zmf << 1 & {4{viol[0]}})"), ('replay_same', 'top.v', "zmg | (zmg >> 1 & {4{viol[2]}})", "zmg"), ('replay_jv', 'top.v', "st <= S_SCAN; jv <= 0;", "st <= S_SCAN;"),
 ('replay_s0', 'top.v', "s0f <= fsl(wzf);", ""), ('clrv_off', 'top.v', "| (st == S_SCAN & dc == 4'd14)", ""), ('so_cold', 'top.v', "if (nodp) begin st <= S_SCAN; act <= 2'b11; zmf <= 4'hf;", "if (nodp) begin st <= S_SCAN; act <= 2'b01; zmf <= 4'hf;"), ('nodp_idle', 'top.v', "nodp ? dc == 4'd14 & idle", "nodp ? dc == 4'd14"),
 # DP
 ('viol_f_tie', 'dp.v', "(eq11 & rw11 & or11)", "1'b0"), ('viol_inn_key', 'dp.v', "(h11 & kn11)", "1'b0"), ('viol_g_tie', 'dp.v', "(lw11 ? zz11 : ~zz11)", "1'b0"), ('viol_lt', 'dp.v', "(lt11 | (eq11 & rw11", "(1'b0 | (eq11 & rw11"),
 ('viol_side_f', 'dp.v', "~h11 & rw11, ~h11 & lw11}", "~h11 & lw11, ~h11 & rw11}"), ('key_ties', 'dp.v', "(b[6:1] >= a[6:1]) ? b : a", "(b[6:1] > a[6:1]) ? b : a"), ('tie_h6', 'dp.v', "km6[g] <= h5 & km[0]", "km6[g] <= km[0]"),
 ('wrap_pixel', 'dp.v', "(dlp ? wq[23:16] : wq[15:8])", "wq[15:8]"), ('wrap_first', 'dp.v', "f0p ? p0 : wq[7:0]", "p0"), ('first_hold', 'dp.v', "wire shift = first8 & ex & sh8 & rw8;", "wire shift = 1'b0;"), ('key_right', 'dp.v', "n[6:1] >= k9[g][6:1]", "n[6:1] > k9[g][6:1]"), ('key_left', 'dp.v', "a[6:1] > b[6:1]", "a[6:1] >= b[6:1]"), ('abs_carry', 'dp.v', "{6'd0, d[7:0], d[8]}", "{6'd0, d[7:0], 1'b0}"), ('abs_own', 'dp.v', "ci7[i] <= cu6[i][8]", "ci7[i] <= 1'b0"), ('mv1', 'dp.v', "first5 & sh5 & rw5 & ln5[g]", "1'b0"),
 ('key_rep', 'dp.v', "{24{h7 & ~first7}} &", "24'd0 &"), ('join_keep', 'dp.v', "~(j5 & ~i5)", "1'b1"), ('join_left', 'dp.v', "if (~(joinp & ip)) lf4", "if (1'b1) lf4"),
 ('bt_nearlo', 'bt.v', '<14', '<10'), ('bt_eligible', 'bt.v', '> 6;', '> 5;'), ('meet_tie', 'meet.v', "tk = lt | (eq & btw[0]);", "tk = lt;"), ('meet_tie_pair', 'meet.v', "rt = lt | (eq & kd_[0])", "rt = lt"), ('meet_tie_run', 'meet.v', "lt5 | (eq5 & xk[0])", "lt5"), ('meet_max', 'meet.v', "(b[6:1] >= a[6:1])", "(b[6:1] > a[6:1])")]
# v7.2: cold start in top (fs), bt (fb), dp (fk) and the k4 key array (k4)
M += [
 ('fs_nf6', 'top.v', 'irow > {nf6, nf}', "irow > {1'b0, nf}"),
 ('fs_big', 'top.v', '(ovf | big | (indone', '(ovf | (indone'),
 ('fs_f64', 'top.v', 'f64 <= fwd & h2 & r2[5:0] == 0', "f64 <= 1'b0"),
 ('fs_vany', 'top.v', 'vany <= |viol | ovf', 'vany <= |viol'),
 ('fs_act', 'top.v', '{vg | fwd, vf}', '{vg, vf}'),
 ('fs_zmg', 'top.v', "zmg <= fwd ? 4'hf : zgk", 'zmg <= zgk'),
 ('fs_s0g', 'top.v', "s0g <= fwd ? 3'd0 : sgk", 's0g <= sgk'),
 ('fs_first', 'top.v', 'hp ? &rp[5:0] & ~fwd :', 'hp ? &rp[5:0] :'),
 ('fs_clr', 'top.v', 'vf}; fwd <= 0;', 'vf};'),
 ('fb_down', 'bt.v', 'down ? (7-k)%5', 'down ? (8-k)%5'),
 ('fb_hold', 'bt.v', '(turn | ~hold0)', "1'b1"),
 ('fb_force', 'bt.v', 'final_burst[1] & ~(cf & turn)', 'final_burst[1]'),
 ('fb_gfirst', 'bt.v', 'gfirst <= gfwd | cf;', 'gfirst <= gfwd;'),
 ('fk_mk', 'dp.v', 'k8[g][0]) & ~fwd}', 'k8[g][0])}'),
 ('fk_hk5', 'dp.v', 'hk5 <= h4 & ~fwd', 'hk5 <= h4'),
 ('fk_sf4', 'dp.v', 'sf4 <= sfp & {8{~(joinp & fwd)}}', 'sf4 <= sfp'),
 ('fk_rec', 'dp.v', 'v8 & ~(fwd & h8) &', 'v8 &'),
 ('fk_col20', 'dp.v', "(i < 20 | s8 != 3'd7)", "1'b1"),
 ('fk_big1', 'dp.v', '&wm8[i][13:8]', '&wm8[i][13:7]'),
 ('k4_c1w', 'dp.v', '(lw6 ? sk6 : wa6) > (lw6', '(lw6 ? sk6 : wa6) >= (lw6'),
 ('k4_c2w', 'dp.v', '(lw6 ? sk6 : wb6) > (lw6', '(lw6 ? sk6 : wb6) >= (lw6'),
 ('k4_gp', 'dp.v', 'k5[0][6:1] >= klp2[6:1]', 'k5[0][6:1] > klp2[6:1]'),
 ('k4_gt', 'dp.v', 'kp[6:1] > k5[g][6:1]', 'kp[6:1] >= k5[g][6:1]'),
 ('k4_ge', 'dp.v', '% 24][6:1] >= kp[6:1]', '% 24][6:1] > kp[6:1]'),
 ('k4_ngt', 'dp.v', 'nxt ? gt7[0]', 'nxt ? gt8[0]'),
 ('k4_nge', 'dp.v', 'nxt ? gp7', 'nxt ? gp6'),
 ('k4_xk9', 'dp.v', 'rw9 ? r9[20:14] : k80', 'k80'),
 ('k4_klq9', 'dp.v', 'klq9 <= klq;', 'klq9 <= kl8;'),
 ('k4_nxt8', 'dp.v', '(ln7[i] & ~first7)', 'ln7[i]'),
 ('k4_in8', 'dp.v', "in8 <= s7 != 3'd7", "in8 <= 1'b1"),
 ('k4_snf', 'dp.v', '(first8 & ex & sh8 & rw8) | (on', '(on'),
 ('k4_sdr', 'dp.v', ' | (r1 & ~l2 & ~r2))', ')'),
 ('k4_xn', 'dp.v', 'nxt | (g < 22 & ln8[(g + 2) % 24] & rw8)', 'nxt'),
 ('k4_xa', 'dp.v', 'wire xa = g == 1 & lw8', "wire xa = 1'b0"),
 ('k4_win', 'dp.v', 'win9 <= sd & ~first8 & r1', 'win9 <= sd & r1'),
 ('k4_gh7', 'dp.v', '(i6 ? mgr[(i + 12) % 24][13:8] : mgr[i][13:8])', 'mgr[i][13:8]'),
 ('k4_wa', 'dp.v', 'k5[i-2][6:1]', 'k5[i-1][6:1]'),
 ('k4_wb', 'dp.v', 'k5[i-3][6:1]', 'k5[i-2][6:1]'),
]
src, out = sys.argv[1:3]
for n, f, a, b in M:
    t = open(f'{src}/{f}').read()
    if t.count(a) < 1: print('SKIP', n, '(pattern not in', f + ')', file=sys.stderr); continue
    d = f'{out}/{n}'; shutil.copytree(src, d); open(f'{d}/{f}', 'w').write(t.replace(a, b, 1)); print(n)
