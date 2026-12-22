# gu_q74bmr (v7.2 RTL ak4, 74+74, 1.58 ns, planned v9). Early rulings 06:35; NO verdict on the version yet
Files read by me on host2:/var/tmp/v7/apr/gu_q74bmr.
1. Net rename: PASS (method and evidence seen). One command, rename_obj u_dp/N4182 N4182_u, on the restored final database, then a fresh session writes everything again.
   A46 #989675 (ECO commands after layout allowed), A77 #995132 (equivalent, all by Innovus, netlist and SDF exported by Innovus). No TA text names a rename (N).
   Seen: net has 2 wires, 2 vias, 2 pins before and after; SCE_pr.v and SCE_pg.v differ in 3 lines, equal after renaming back; SDF equal except line order; GDS content equal; all reports equal; final settings 2.900 / 0.1, targets 0 / 0, path_groups.rpt empty, 0 errors.
   proof.txt ends with "PROOF FAIL": its DEF compare is order-sensitive in the pin list. Own compare with sorted pins: 186388 = 186388 statements, equal. Two nets only list their pins in another order.
2. Path groups for late unknown values: PASS, explicit. A80 #995139 (own groups on chosen register pins with slack adjustments; to be removed before final timing, SDF AND saving of the final database), A48 #991015, A65 #993690 (both signs).
   Seen: 11 groups arx_3..14, 1621 pins, adjustment +0.035 .. -0.13; removed in log; final database restored fresh: no group, target slack 0.
3. Temporary clock: the log shows NOT "uncertainty 2.90 - P" but create_clock 1.580 with uncertainty 0.1 (real_period) and adjustments r2r/in2r +0.08, r2o +1.08. PASS: A104 #998049 (shorter period), A65 (positive adjustment). r2o effective 1.58+1.08 = 2.66 < 2.90, so nothing looser than the final constraints. SCE_sign.sdc (2.90) reloaded before final.
4. Clock cells: 116-odd resized plus new FE_USKC inverter pairs, listed in gu_q74bm/out/ck_changes.txt, all said to come from optDesign -postRoute. PASS by reading (gu_n68 ruling, A43-2 #989258) IF my own compare confirms it: OPEN.
   CKKEEP: dont_touch on 105 clock cells towards the SRAMs in the repair. No cell is changed by it; it only keeps what CTS and the optimiser made. PASS by reading, not the Q200 case. No line "CKKEEP changed n of 105" in the log, because the run was resumed: OPEN, needs a list compare.
5. Run was interrupted and resumed (apr.log.061143, apr.log.failed_restart, FROM=finish 06:13:35). OPEN: which saved state DBS/pr is, and that it equals the state after pass 2.
OPEN also: package, plain-netlist LVS, DRC, Formality, PrimeTime 1.58, 12 simulations, xgate 39/39 at 1.58 with this SDF, reset runs, 3,998-run regression log, RTL md5, report, ADFP, fresh fetch.
## Own clock cell compare (before 06:34, 6 saved netlists of gu_q74bm + SCE_pr.v of gu_q74bmr)
st_cts -> st_route: 0 gone, 2 new (FE_USKC11277/8). st_route -> st_prepro0: 0 gone, 10 new (FE_USKC pairs), 104 type changes. st_prepro0 -> st_pro1 -> st_pr -> final SCE_pr.v: 0 gone, 0 new, 0 type changes.
So the interrupted repair run changed NO clock cell; CKKEEP point closed. 32 pairs CLKINVX4 / NOR2X6 intact. Totals: 12 new, 104 resized, 0 gone.
Item 4: PASS by reading for the netlists; still OPEN: no hand command in the parent logs (first view of the eco commands shows none after the pairs; full read to do).
ck_changes.txt labels FE_USKC11277/8 as "optDesign -postRoute", but they are already in st_route.v (so made by post-CTS optimisation). Label wrong, not blocking; must not go into the report.
SCE_pr.v has 5 cells less than st_pr.v: probably the ANTENNA cells left out by -excludeCellInst; to confirm.
The 5 missing cells are the ANTENNA cells (5 in st_pr.v, 0 in SCE_pr.v, by -excludeCellInst): closed. Parent logs gu_q74b and gu_q74b58, and all three logs of the repair: netlist commands only for the 32 pairs before CTS; no ecoChangeCell, deleteInst or other hand change. Item 4 PASS by reading, closed.
Resume: apr.log.failed_restart stopped with IMPIMEX-7023 (library files missing inside the copied DBS/pr.dat); a later restart worked. OPEN: proof that DBS/pr = state after pass 2 (st_pr.v and st_pro1.v have the same number of cells and the same clock cells, a first hint).
## Sign-off seen so far (06:35)
- Resume of the repair: CLOSED. Own md5: pass2.dat and pr.dat have equal SCE.route.gz (d6c6181d) and SCE.place.gz (90557090); st_pro1.v = st_pr.v but for date and command. Log: TERM signal from outside after the repair.
- ck_changes_7logs.txt: labels of FE_USKC11277/8 now right (postCTS). 116 changes = 104 resized + 12 new, as in my own compare.
- LVS on the plain netlist: physical.v = SCE_pg.v, layout.gds = SCE.gds; 0 unmatched nets / instances, only 31 / 85 SRAM black-box ports. PASS.
- DRC: CLEAN, 0 violations, same GDS. PASS. - Formality: 20564 / 0 failing, imp.v = SCE_pr.v (51706d0c), ref.v = netlist.v (f67866b7). PASS.
- 10 ps simulations 6 of 6, tchk 0, sdferr 0, files md5 = export. PASS. 1 ps: open.
- PrimeTime 1.58, md5 = export (SDF e7faf4ae): register paths 0 failing, worst +0.013. sta.all: 34 output ports fail with the 1 ns output delay at 1.58 (-0.86); own measurement only, outputs are signed off at CYCLE 2.90. "0 failing" may only be said of register paths.
Open: 1 ps simulations, SUMMARY.txt, xgate + 13x3 resets (2069d01c, host4), package, report, ADFP, fresh fetch.
- Layout chain record host1:/var/tmp/v7/host6_db/gu_q74bm/chain/README.txt read; line numbers and hashes checked against its logs (see message). Process ended by the layout session itself after pass 2. pr_best of 06:06:56 (other hash) NOT used.
## 06:37 sign-off runs of 96eac804 ended, read by me
- 12 of 12 simulations at 1.58 (10 ps and 1 ps), 0 timing checks, 0 SDF errors, only SDFCOM_UHICD (A107), netlist and SDF md5 = export. PASS.
- PrimeTime listing by class: 0 failing register paths, worst +0.013. PASS (register paths only).
- SRAM low pulse from SDF at 1.58: smallest 0.905 against 0.887. PASS.
- SUMMARY_raw.txt has one FAIL ("no clock cell changed by hand: 3 logs read ... no start marker"): only the parent logs were missing; repeated with 7 logs: PASS, and equal to my own compare. Closed.
- Settings 2.900 / 0.100, setup +0.297, hold +0.010; die 3496078.200. Cycles PAT2 + PAT5 = 60388 -> x 1.58 = 95413.04 (to compare with design.spec).
Open: xgate, resets, package, report, ADFP, fresh fetch.
## Package v9 (read 06:39-06:43), host1:/var/tmp/v7pack72/v9
- ADFP c5276953 48,733,953 B, 65 files, same tree as v8, all 65 hashes = kit list; COOL a9c751e5 1,234,015 B, 4 files byte-equal to ADFP; report 973d3d23; kit 8744283b. PASS.
- Kit against v8's kit: only CANDIDATE, EXPECT, the hash lists and the package differ; scripts and libraries byte-equal. PASS.
- RTL SCE.v = frozen v72_ak4 (md5 as FREEZE_v72.md), same tokens in 7 of 7 modules. SCE_syn.v f67866b7 = Formality reference. SCE_pr.v / .sdf = signed-off files (51706d0c / e7faf4ae). GDS 2dcf5073 = file of ICV DRC and LVS. PASS.
- EXPECT: content hashes computed by me: SCE.gds 81f63102, summaryReport 4567f809: equal. PASS.
- Database: SDC text same as v8 (2.90, 0.1, propagated), SCE.mode byte-equal to v8. Re-saved with RC tech file: all outputs SAME (gu_q74bmr.pre). Its two tracebacks: the home reference folder did not exist yet; the ICV run of the restored GDS is clean. PASS.
- design.spec: 603880.00 / 211358.00 / 95413.04, 3496078.200, 0, pass. PASS.
- Report: 5 pages, English, single column, four parts, pictures new for this layout. Recounted: 482 / 158 clock gates, 14 DLY4X1 (12 i_in_data, 2 i_seam_num), 104 = 94 INV + 7 CLKINV + 3 TLATNCA, 12 added, 74,195 cells, cycle split sum 60,388, scores, 1,026 images, 1,195 timing runs. PASS.
  Wording, not blocking: "1.56 ns and 1.58 ns in two post-route passes": in fact two passes at each period (parent log 13668, 17165; repair log two optDesign). The rename sentence is right. Fig. 3 titles say "team055 v7" (internal name, same as v8).
- 13x3 resets (host4 gate13x3.log, SDF e7faf4ae): 45 of 45 (s, x, z 15 each), 0 violations, 0 SDF errors; smallest SRAM low 0.912. PASS. Column "xre" is 1-2 in the x runs: meaning to be asked.
- RTL: 3,998 runs 0 fail on the frozen md5; 2,704 resets 0 fail, RTL a8f35a73 = md5 of the five files in alphabetical order (computed by me). PASS.
Open: xgate 39/39, all-edges SRAM monitor (my condition for v7.2), home rehearsal, ADFP part B (started 06:40:21), fresh COOL fetch + ADFP view.
- xgate: reported by main 39 of 39, 0 violations, files 51706d0c / e7faf4ae, end 06:42. Log not yet read by me.
- HOLD by main: two v7.4 bundles gave silent wrong outputs; v9 waits until the root cause is shown not to exist in v72_ak4. I support it: a wrong output on hidden patterns would cost the whole performance score (spec p. 36). No RULES: PASS before that evidence is read by me.
- COOL fetch: arranged by me with d3aa8bc2 at the "5 minutes before the end" line of 779b7e91, incl. submissions/self.
- xgate: PASS, read by me: log md5 fd3abec3, res.txt on host4 39 lines RESULT PASS, errors 0, viol 0 each, period 1.58, all delay arcs annotated (IOPATH100=1 is a required condition in xgate.sh), SDF e7faf4ae.
Open now: root cause of the v7.4 wrong outputs against v72_ak4 (main's hold), all-edges SRAM monitor, "xre", home rehearsal, ADFP part B, fresh COOL fetch + ADFP view.
- "xre": number of releases of the forced unknown value (1 or 2 resets per run), not an error. Closed.
- SRAM monitor on the RTL v72_ak4, PAT0-5, 32 macros, read by me (srammon.ak4/result.txt, PAT2 sim.log): last unknown WEN / address at 10.000 ns = first reset edge; after it always known. A142 #999692, A191 #1000977: PASS. rst_wen_not1 = 3 at the three border SRAMs (2 elsewhere): same as in the accepted v7; there CEN is 1 from the first reset edge on (top.v 323), so no access. Limit: the monitor looks at WEN / address whenever CEN is not 1; CEN unknown alone gives no count.
- Same monitor on the netlist with SDF at 1.58, 7 images: running (2069d01c).
- SRAM monitor on the netlist with SDF at 1.58 (host4:/var/tmp/v7mut/q74r/mon), 5 complete runs read by me: 32 macros each, outputs right, 0 timing violations; last unknown WEN / address at most 4.225 ns in every run. For 20 macros the SRAM clock pin sees one more edge while i_rst is already high (2.60 ns); that edge is the delayed i_clk edge at 1.58 ns, before the reset. The edge at 4.2 ns = i_clk 3.16 ns + clock tree = the first edge that samples the reset. Same picture as in v7 (WAL_1, WAL_2). A142-1 #999692, A191 #1000977: PASS. Condition closed. IMG00 / IMG01 at 32 seams still running.
Open now: main's hold (root cause of the v7.4 wrong outputs, fuzz on v72_ak4), home rehearsal, ADFP part B, fresh COOL fetch + ADFP view.
- Home rehearsal read by me (verdict.txt): ALL_DONE 06:46:34 fails 0, 43 PASS, 0 FAIL / STOPPED, 24 of 24 simulations, 65 files, 14 of 14 replaced, die 3496078.200, products 603880.00 / 211358.00 / 95413.04, both restores SAME, GDS SAME. PASS. Home archive db3ef1b0..., 48,768,529 B: must NOT be submitted.
- For the ADFP run, SCE.gds may be SAME, SAME_ORDER_DIFFERS or SAME_AS_HOME_RESTORE (all three = equal content, see FINAL_gu_p72mt.md).
Open now: main's hold (v7.4 root cause against v72_ak4), ADFP part B, fresh COOL fetch + ADFP view.
## Main's hold (wrong outputs of v7.4 bundles): CLOSED, read by me 06:53
- Cause (rot/hz/ANSWER.md): the v7.4 candidates start the join earlier and read a cost one row old. v72_ak4 keeps the original start: smallest distance 6 cycles, 5 needed. Reason by reading; measured 750 runs of v72_ak4 with a distance meter: 0 old reads; the control j1_g shows them (125 of 750 runs, all images still pass).
- Fuzz: 30,000 different runs of v72_ak4 (out.g1, out.g2, out.host1 in /var/tmp/v7bal/mass, out.txt in /var/tmp/v7ver/mass), 0 failures; simulator built from the five frozen files (same binary as the cache folder, md5 checked). Control: j1g fails on 15 images of the same generator.
- Own run: these 15 images on v72_ak4 and v7.1: result in the session log, see next line.
  Result: 15 of 15 PASS on v72_ak4 and 15 of 15 on v7.1, 0 output errors.
Open now: ADFP part B, fresh COOL fetch (I ask d3aa8bc2 at the "5 minutes" line) + ADFP view, final line.
- ADFP view for v9 (relayed): START 06:57:09, END 06:57:20, nothing new or changed; /homework/cvsd still 06:00:16, not readable for us. Own home: v3, v6, v7, v8. Limit from this view: 07:27:09.
- COOL fetch live4 ordered from d3aa8bc2 right after that message.
- COOL fetch live4: 06:57:48 to 06:58:14, 14 requests, all HTTP 200, SHA256SUMS OK. Only submission_self.json differs from live3 (attempt 6 = v8, 2026-12-22T22:29:00Z, not late, 1,221,475 B, id 10972784: v8 confirmed by my own reading). Discussion 360 entries, nothing added, changed or removed, no reply to #1001610. PASS. Limit for both sources: 07:27:09 (ADFP view is the earlier start).
- Prepared COOL v9 folder: size and hash right (a9c751e5, 1,234,015 B), STEPS.md = v8 procedure with v9 names, NOT RELEASED, three OPEN fields. PASS.
- Part B ended, all points closed: see FINAL_gu_q74bmr.md
