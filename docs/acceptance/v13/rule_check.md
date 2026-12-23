# v13 candidate = v74_Aq_72f56, 1.56. SCE_pr.v 32ab3e44, SCE_pr.sdf e69c9d3d, SCE.gds f637ddb8, netlist 8a153ed4, SHA256SUMS b1725066. OPEN.
DONE: 4 clock swaps confirmed.
OPEN: RTL + synthesis v7.4q (SCE.v 697607e0); data edits (41 lines changed_cells.txt, 23 flop types, 6 moved, 14 repeater commands, QN repairs); sign-off; sramgeo + railgeo; tests incl. natural_x_start.txt, xsafe.log, gate13q form; package, report, rehearsal; part B; ADFP view + COOL (confirm attempt 10); user told about the 4 swaps.
SIGN-OFF read by me (SUMMARY c04169ea): PASS. FM 19518/0 on 8a153ed4 / 32ab3e44; LVS SRAM class only; 12 sims.
RTL + SYNTHESIS (kit 7b15f538): PASS. SCE.v 6edbbd5a differs from v12 only by the S_DRN phase one cycle shorter (jgo dc 0, wup dc 1, dend dc 3); syn.tcl only 0.40 > 0.399 compile uncertainty, inside the section; DC +0.25 / +0.07; regression 4,360 runs 0 fail, RESET ALL PASS.
Cycles 15605 18756 29005 18403 26223 30432; 59,437 x 1.56 = 92,721.72 ns; area 3,451,309.841.
HAND EDITS, own list. Before routing: 14 ecoAddRepeater = 8 BUFX20 + 24 inverters (now 20 INVX20, 3 CLKINVX12, 1 INVX8, resized later by optDesign), 1 flop lr7_reg_21__6_ DFFX2 > DFFQX2. No sce334 inverter.
After the last optDesign: 23 flops = 15 DFF > DFFQ, 1 DFF > DFFHQ (wcen_reg), 7 size only (su7_21_6, lr7_21_5/6/7/8, r9_2, wm8_21_13); 13 data cells resized; 6 input swaps; 6 flops moved (max 3.22); 4 clock swaps; no cell added or removed.
SECOND READING q56_reading.txt cac6a941: PASS (Innovus twice 0 below 0, +0.0021, hold +0.0098; no jump at 1.55). clkcheck b5521f64 stopped at the empty command ecoDeleteRepeater -inst {} (72t56 apr.log 13698, deletes nothing); see diff.
PACKAGE, 2026-12-23 until 13:18, read by me: PASS. kit a9fc82a2; report 2c74f890 (5 pages); COOL candidate b67c312a (from host2) = 4 files, same names as v12, each equal to the kit file (SCE.v 6edbbd5a, rtl_sim.f 67acc668, design.spec 82b07e3d, PDF 2c74f890).
REPORT NUMBERS checked: sweep 1.558 pass / 1.556 17 violations / 1.552 no output; CLK>Q max [lib value]; 7 DLY4X1, 6 on i_in_data; optDesign 76 clock cells resized (71/4/1, no family change), 16 added; 1302-2 = 1,300 images; 1,211 gap runs, 0 fail; cycle breakdown sums to 59,437.
GEOMETRY logs read (host2, 13:08): SRAMGEO PASS (pairs 0, cells on shapes 0, in OVERLAP 0, 16.95 um), RAILGEO PASS (146 rails, 0/0). clktest.log read: v12 output unchanged, q PASS, planted errors p1-p4 all rejected. Changed clkcheck accepted.
TESTS read: period_sweep, qarc, ta_v3_reset (PAT0-5 seen, 0 violations).
Mac offline since about 13:08: part B not started, no COOL fetch until main says so.
Photo mean recomputed from the logs: 149 photos, 31,765.07 = report.
HOME REHEARSAL verdict.txt read 13:21: 45 PASS, 0 FAIL, COOL 4 files byte-equal, 6 of 6 + 24 of 24 simulations. PASS.
2069d01c logs read 13:22: xgate 39/39; gate13x3 (SCE_pr.v 32ab3e44, SDF e69c9d3d) s z r y 15/15, 0 violations, x 0/15 reported; xsafe.log: 1 gate U1872, constant 1 proven from v5=0, diff = that gate only, copy 58690e12 -> ruling condition 3 met.
X margin 19/19 images, 0 setup, 0 width, 0.044 after 300 ns (limit 0.030): PASS. First data after reset 0.011 (Tbin), 0.013 (Tblk, Tchecker), 0.036/0.040 (IMG00/IMG01); positive; v11 had 0.015, v12 0.030. Pin names asked.
OPEN: natural_x_start.txt, srampin.txt, md5 list at end, CHECK73, part B, ADFP view, COOL.
2069d01c COMPLETE, FILES.txt a8e1e000, read 13:27: every listed md5 agrees with the file. natural X start on 32ab3e44 / e69c9d3d, TA testbench v3: 10 ps and 1 ps, 12/12 PASS, 0 violations; retry flops 0 X from the release of reset. Corrected monitor source read (natx.sh, samples at each SRAM CLK pin; CEN X always counted, WEN/A only when CEN = 0): 0 of 499,457 to 973,921 edges per run. The old "3 X events" were at the i_clk edge: WAL_0 address known at 87.462, own edge 88.337 with CEN 0. Not a fault; old log read. Address X while CEN = 1 before the first access = no access.
srampin 19/19, 0 violations: PTR_3 CEN +0.006, IMG_3 A[1] +0.009, WEN +0.166, D +0.079, no X within 2 ns of an edge. PASS.
First-data margin 0.011 / 0.013: u_dp/drl5_reg_6_ and dr5_reg_3__7_; final.rpt read by me: static slack 0.008 / 0.007, so covered by STA. PASS.
RULING_forcedX conditions 1-4: met, 5: no case.
OPEN: CHECK73, part B, ADFP view, COOL (confirm attempt 10).
OWN RUN 13:28 (s13/natwen.sh, natwen.txt; host4:/var/tmp/v7rules/natwen), PAT0, unmodified files, any X on CEN or WEN whatever CEN is: last CEN X 4.152 (first reset edge), last WEN X 5.712 (second reset edge, CEN already 1), i_rst falls 7.240, none after; 15,605 cycles, PASS, 0 violations. A142 #999692, A191 #1000977: PASS.
CHECK73 list read 13:29.
CHECK73: 87bb0c97, 50 PASS, 0 FAIL: PASS. User has the list of the four swaps since 13:08 (main), no objection so far.
STATE 13:30: everything that can be checked without ADFP and COOL is PASS. OPEN only: part B + final ADFP hash, ADFP view, COOL live8 (new texts, deadline, attempt 10). Verdict not given.
## 14:34 live8
START 14:33:11 END 14:33:33, 14 of 14 requests ok, sums ok; diff -r live7 live8: only FETCH/SUMS and submission_self differ -> views, announcements, assignment, files identical: no new TA text. Deadline 23:59:59. Attempt 10 = v12, att 10975163, 1,213,121 B, 13:06:08, not late: CONFIRMED (seen by me). Valid for a submission until 15:03:11.
OPEN: part B + final ADFP hash, ADFP view.
## 14:42
Edge rail (own feed, 15 stacks to METAL6 per rail, and touches the SRAM ring): ALLOWED (RULING_edge_rail.md), also v12.
ADFP view (779b7e91) START 14:37:16 END 14:39:32, complete: only the hourly change of /homework/cvsd (14:00:28) and our v12. PASS until 15:07:16.
OPEN: part B result + final ADFP hash.
