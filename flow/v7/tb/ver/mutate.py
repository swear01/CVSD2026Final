"""mutate.py RTLDIR OUT: one mutated copy of the RTL per line of the table; a mutation whose pattern is not found (RTL changed) is reported and skipped."""
import os, shutil, sys
M = [  # name, file, old, new
 ('q_mask_edge', 'top.v', '(i <= wl2) & ~', '(i < wl2) & ~'), ('last_deleted', 'top.v', '== w[7] - 5\'d1', '== w[7] - 5\'d2'), ('drain_no_wait', 'top.v', '& ((viol == 0 & ~nodp) | (~fhv & ~ghv & wfn == 0 & ~ep & icen == 8\'hff))', ''),
 ('replay_both', 'top.v', 'nodp ? 2\'b11 : viol', 'nodp ? 2\'b11 : 2\'b01'), ('clash_off', 'top.v', 'wire clash = |(fgr & ggr);', 'wire clash = 1\'b0;'), ('minqueue', 'top.v', 'fcn <= 3\'d2', 'fcn <= 3\'d3'),
 ('minqueue_g', 'top.v', 'gcn <= 3\'d2', 'gcn <= 3\'d3'), ('spacing', 'top.v', 'tmf <= 3\'d5;', 'tmf <= 3\'d4;'), ('spacing_g', 'top.v', 'tmg <= 3\'d5;', 'tmg <= 3\'d3;'), ('edge_wait', 'top.v', '~fhv & ~epend', '~fhv'),
 ('cold_ahead', 'top.v', 'irow > {1\'b0, nf}', 'irow >= {1\'b0, nf}'), ('seam_count', 'top.v', 'nodp <= so & (seam != nseam)', 'nodp <= so'), ('wall_rd_idx', 'top.v', '3\'d4 + s1[2:1]', '3\'d5 + s1[2:1]'),
 ('rel_off', 'top.v', '(nodp | rg4)', 'nodp'), ('out_stall', 'top.v', 'fc != 2\'d3', '1\'b1'), ('btgo_x', 'top.v', 'btgo <= md_ & (st == S_MEET);', 'btgo <= md_;'),
 ('viol_f_tie', 'dp.v', '(eq10 & rw10 & (o10 == R))', '1\'b0'), ('viol_inn_key', 'dp.v', '(h10 & (kk10 != rk10))', '1\'b0'), ('viol_g_tie', 'dp.v', '(lw10 ? zz[0] : ~zz[0])', '1\'b0'), ('viol_lt', 'dp.v', '(lt10 | (eq10 & rw10', '(1\'b0 | (eq10 & rw10'),
 ('key_ties', 'dp.v', '(b[6:1] >= a[6:1]) ? b : a', '(b[6:1] > a[6:1]) ? b : a'), ('tie_h6', 'dp.v', 'h6 & km6[g]', 'km6[g]'), ('wrap_pixel', 'dp.v', '(dl4 ? wq[23:16] : wq[15:8])', 'wq[15:8]'), ('wrap_first', 'dp.v', '(f04 ? p0 : wq[7:0])', 'p0'),
 ('first_hold', 'dp.v', '((sh8 & rw8) ? kn : k8[g])', 'k8[g]'), ('mv1', 'dp.v', 'first5 & sh5 & rw5 & ln5[g]', '1\'b0'), ('key_rep', 'dp.v', 'h7 & ~first7 & ((g == 0 & lw7)', '1\'b0 & ((g == 0 & lw7)'), ('join_keep', 'dp.v', '~(join4 & ~i4)', '1\'b1'),
 ('bt_nearlo', 'bt.v', '<14', '<10'), ('bt_eligible', 'bt.v', '> 6;', '> 5;'), ('meet_tie', 'meet.v', 'cross_key[0]', '1\'b0')]
src, out = sys.argv[1:3]
for n, f, a, b in M:
    t = open(f'{src}/{f}').read()
    if t.count(a) < 1: print('SKIP', n, '(pattern not in', f + ')', file=sys.stderr); continue
    d = f'{out}/{n}'; shutil.copytree(src, d); open(f'{d}/{f}', 'w').write(t.replace(a, b, 1)); print(n)
