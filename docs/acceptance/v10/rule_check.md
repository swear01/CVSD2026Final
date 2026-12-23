# v10 = v7.3 (v73_i12) at 1.58, read-ahead 08:11-08:18. NO VERDICT YET. gu_s72f58 (72,72, first), gu_s74cr58g (74,74, fallback)
## Hand edits on data cells after routing: PASS on the method (texts from live4, 06:58)
- A46 #989675: Innovus ECO commands on the post-layout = （原文略，見課程討論區 #989675）, allowed. Q46 names swapping / inserting cells where we choose.
- A77 #995132: not limited to buffers and sizing; logically equivalent replacements allowed. Asked case = flop with constant pin -> flop without that pin, unused TIEHI removed. Same kind as fa_reg_1__7_.
- A43-2 #989258: no manual change of the SYNTHESIZED netlist (so input netlist of the APR must be the DC output, unchanged).
- Conditions of A77: all through Innovus commands; netlist AND SDF exported by Innovus; timing, DRC/LVS, simulation all met after the last change.
- Not covered: clock cells swapped for the SRAM low time (Q200 #1001610, open); clocking architecture (A112 #998686, forbidden).
## Netlist compare, own script s73/look.py (edit states, not yet the finals)
- s72h58 > i58: U14783 OAI222XL > X1. > j58: fa_reg_1__7_ EDFFTRXL > DFFTRX4, TIEHI V7_TIE__LTIEHI_1 gone. > k58: jrun_reg DFFXL > DFFX1, U7051 NAND2X6 > X4. Nothing else.
- s74cr58k pass1 > n: U2737 INVX8 > X12, U5366 XOR2X2 > X1, U4296 NAND2X6 > X8 with inputs A/B exchanged (same function). > q: same flop swap, TIEHI _2 gone. > u: jrun_reg, U4974 NAND2X6 > X4. Nothing else.
- slow.lib next_state: EDFFTRXL (E RN D)+(!E RN IQ), DFFTRX4 (RN D): equal with E=1. D, CK, RN, Q nets unchanged. DFFTRX4 not dont_use.
- dont_use cells: only 3 TIEHI per netlist (standard tie insertion, A11 #982453).
- s72r58 pass1 > s72h58: 34 changed, 8 new, incl. 6 new clock inverters FE_USKC9321..9326 (3 CLKINVX4 pairs) and 3 flop CK pins moved to them (prev2_reg_2_, fo2_reg, go1_reg). Names = tool useful skew, same case as gu_n68; MUST be proven by the r58 log and snapshots.
## Open for the verdict
1. Final netlist = checked edit state + finish changes only (qnfix, deleteEmptyModule of 300 empty modules, case rename, filler).
2. FE_USKC9321-9326: closed, see RULING_flop_CK.md. Still: gu_s72 log up to cts, no hand edit of a clock cell except the SRAM pairs.
3. DRC/LVS/conn/geom, Formality, PrimeTime on final files; 12 sims, xgate 39, resets 45, SRAM monitor, own SDF, 0 violations at 1.58.
4. Fallback: sr_reg_15__9_/D PrimeTime prints -0.0000 at 1.58 = no margin. Also X-time predictions below 0 (s74u: ugr_reg_0_ -0.030; s72k: wdd_reg_1_ -0.014): X-caused violations not exempt (A84, A122), simulation must show 0.
5. Report must say that data cells were changed by Innovus ECO, incl. the flop type change; list delivered; v7.3 numbers.
6. FREEZE.md not found by me under v7/v73/i12 (host1 checkout is no git checkout of it; host2 worktrees neither): path needed. Freeze md5s already checked 06:55.
7. Fetch: COOL incl. submissions/self + ADFP view, at most 30 min old, on 8448ba3e's word.

# gu_s72f58, layout + synthesis part, 08:29-08:40. NO BLOCKING FINDING SO FAR; still no "RULES: PASS"
Copy: host2:/var/tmp/v7/keep/gu_s72f58_1.58_full, SHA256SUMS md5 e8e6dfa3..., every file checked. SCE_pr.v f1699bcd, sdf 6d6ee711.
| Item | State | Evidence read by me |
|---|---|---|
| RTL | PASS | package SCE.v 196eb23a = freeze v73_i12 with debug sections removed, all 7 modules token-equal |
| Synthesis | PASS | syn.tcl identical to v9 (checked then) and to the kit outside the allowed part; SDC only CYCLE 2.30; written SDC 2.30 / 0.1 / 0.5; one session; LBR-0 line = known course flow; APR input netlist.v 3be3f7eb = the DC output |
| Saved SDC and reports | PASS | final.dat: 2.90, unc 0.1, 1 ns on 42 inputs and 34 outputs, propagated, no exceptions, target slacks 0; setup +0.307, hold +0.011, 0 DRV, pulse / period / gating clean |
| Geometry, connectivity, antenna, checkPlace | PASS | 0 each |
| ICV | PASS as before | DRC CLEAN; LVS only SRAM blackbox ports, 0 unmatched nets / instances (A16: graded on Innovus reports) |
| Formality | PASS | 19,522 passing, 0 failing; 300 unmatched, all in the reference |
| Clock cells | PASS | logs of all steps read: s72, net repair (= gu_s72nC), r58, h, i, j, k, final. After CTS no hand command on a clock cell; 112 tool changes, all between snapshots around optDesign; 32 own pairs before CTS |
| Chain | PASS | net_repair after = r58 start, equal; ne8_after > final only 300 empty modules gone |
| fa_reg_1__7_ | PASS | RULING_flop_CK.md |
| 12 sims at 1.58 | PASS | 6 patterns x 10 ps / 1 ps, 0 timing violations, cycles 15621 18856 29152 18425 26273 30496 |
Full hand-edit list for the report / list: net repair ia_reg_2__5_ DFFQX2>DFFHQX4, V7_NET_C BUFX20, FE_ECOC0-3_ia_13 INVX20; h58 U5815 U9084 U7220 idd_reg_23__6_ s1_reg_1_ oa_reg_29_; i58 U14783; j58 fa_reg_1__7_ + tie; k58 U7051 jrun_reg; QN fix idd_reg_23__6_ + sce334_qninv_0.
Thin margin, no rule point: 2069d01c says slowest SRAM CLK>Q [lib value] ns; below that read data is lost without a message. 8 ps left at 1.58. PERIOD in the package must be exactly 1.58.
Open: resets 45/45, xgate 39/39, X margins, SRAM monitor on this netlist (2069d01c); reopened database timing at 1.58 (information for main); package, report, home rehearsal, part B; COOL fetch incl. submissions/self + ADFP view.

# Sign-off rest and candidate package, 08:39-08:50. NO BLOCKING FINDING; no "RULES: PASS" yet
- xgate 39/39 (xgate.log 7d0cccfd), 45/45 resets (gate13x3.log 789bd38b), X margins 19/19, min 0.115 (3d10c3ae), all at 1.58 on SCE_pr.v f1699bcd / sdf 6d6ee711: files read, md5 as in TABLE.txt.
- SRAM monitor on the netlist, PAT0 (package run rstmon.txt): last unknown CEN/WEN/address 4.283 ns, before the second reset edge at 4.740 ns; 0 unknown after; 0 violations. PASS (A141, A142, A191).
- SRAM CLK>Q [lib value]: no TA text has such a limit; it is our own. Rule view: pass, because all simulations at 1.58 pass with 0 violations.
- Candidates: ADFP 39407d0a..., 47,270,498 B, 65 files; COOL bcb52bbe..., 1,199,132 B, 4 files. File list = v9. RTL, netlists, SDFs and GDS (25b3843d) equal the signed ones. RTL and report equal on both sides. .f files unchanged from v9. Saved SDC 2.90 / 0.1, latency files empty.
- design.spec: 59,648 x 1.58 = 94,243.84; 596,480; 208,768; area 3462062.304: correct.
- Report: 6 pages; no page limit (A164-1 #1000302). Numbers checked: 9 + 1 edited cells, 5 repeaters, 24 / 13 delay cells, 133 clock gates, 102 + 10 clock cells, 1,294 / 1,180 runs, 1.572 / 1.571, sweep 1.574 / 1.570.
- Report wording, not blocking: "together with slack adjustments, and target slacks" leaves out the temporary path groups (r2o, r2r, in2r, sramq, icge in the logs of gu_s72, r58, final; removed before the reports). v9 named them. Should read "together with temporary path groups, slack adjustments, and target slacks".
- Correction to my edit list above: the QN fix (sce334_qninv_0) is in no final netlist, so it does not belong in the report.
Open: check73, home rehearsal, part B, ADFP view, COOL fetch.

# Final home package, 08:55. NO BLOCKING FINDING; no "RULES: PASS" yet
- COOL b6a32b1d..., 1,198,546 B, unpacked: RTL 0b14b1bc, design.spec 220007f5, rtl_sim.f 67acc668 equal the candidate checked before; only the PDF is new, 8ed1895e, 5 pages, text difference read.
- ADFP candidate 41ab978c..., 47,269,858 B: only the PDF differs from the checked 39407d0a. Part B replaces 14 files on ADFP, so its final hash is new and must be compared with these.
- check73: all PASS. Home rehearsal: fails 0, GDS content hash dcc67a34 = EXPECT, 24 + 6 simulations pass.
Open: part B, ADFP view, COOL fetch (start on 779b7e91's "5 minutes before the end" line).

# 08:5x main: COOL b6a32b1d and kit 825fcb35 WITHDRAWN (report 1.2 item 6 "No value saturates or wraps" wrong). My checks of the PDF and archive hashes above no longer count for a verdict; design file checks stay valid only if the new files are byte-equal.
Known-good files: SCE.v 0b14b1bc, rtl_sim.f 67acc668, design.spec 220007f5 (sha256); ADFP list = pk2/a except the PDF.

# 08:58 part B runs since 08:56:10 with kit 825fcb35; repack afterwards. My line "a run with 825fcb35 does not count" is WITHDRAWN.
repack.sh (host1:/var/tmp/v7wayback, 08:56 version) read: needs old verdict fails 0, checks tested archive against its list, swaps only reports/team055_report.pdf, stops at any other file or name difference, unpacks and compares the new archive, 4 COOL files byte-equal. The PDF is no input of any tool run, so the results of part B hold for the other 64 files. Accepted under: 64 files identical in both lists; design.spec 220007f5 unchanged; new PDF read by me; COOL archive with the same 4 files.
The archive gu_s72f58-1.58_vm.tar.gz (old report) must not be submitted.

# FINAL COOL package, 09:2x: 651a53bc..., 1,198,408 B, PDF cae37807... Checked by me: see s73/fin. PASS on the package part; no "RULES: PASS" yet
- Border check sentence (1.2 item 6): confirmed. dp.v 348-361 read by me (cut nw9 compared with r9[13:0]); b8f6e600 confirmed main's steps (a)-(c) against the RTL: stored <= 16,320, candidate <= 16,575; smallest distance removed seam to border 5 columns, hiding would need M(inner) >= 15,874, possible at most 15,746. Holds without a spare row. Wider window only adds distance; induction over passes. Model with the same cut: 454 images i12, 0 missing repeats, 0 extra on PAT2, PAT5, 149 photos. Hand proof, no tool proof. Read in the chat of main, not in a file.
- Final COOL package: 4 files checked by me, 3 equal my list, PDF cae37807, 5 pages, text equal draft r2.
Open: part B fails 0; repack: 64 files = GOOD_a.sha256, PDF cae37807; ADFP hash + size; ADFP view; own COOL fetch.
- 09:22:38 COOL fetch live5 requested from d3aa8bc2; ADFP view started 09:22:07 (limit 09:52:07)
- COOL live5 09:22:45-09:23:09, read by me: 14 requests ok, sums ok, 363 entries, nothing new / edited / deleted against 09:00; against live4 only #1001679, 1001681, 1001682 (all Yes, no effect on v10). Announcements, assignment, modules, folders, slides v2, kit v3 same as live4. Due and lock 23:59:59, attempts unlimited. Attempt 7 = team055_final_v9.tar.gz, 07:06:24, 1,234,015 B, id 10972895, not late: v9 CONFIRMED BY ME.
- Limits: COOL until 09:52:45, ADFP view until 09:52:07.
- ADFP view (779b7e91) START 09:22:11, END 09:23:49: only /homework/cvsd changed (90112 B, mtime 09:00:48); /path/to/share/tech, syn.sdc, syn.tcl, motd, homes unchanged; no new notices. Valid until 09:52:11. Our home: v3, v6, v7, v8, v9. Limit for the PASS: 09:52:11.
