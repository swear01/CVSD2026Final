# CHECK v14 = v74_Aq_142f56 (pre-check 16:16, on the RUNNING export directory; repeat on the freeze folder)
Files: st_clkswap_before.v 8a99ed72, st_clkswap_after.v 11149b20, st_pro1.v fd764743.
PASS  before > after = exactly 4 lines: 01252 INVX16>INVX20, 00070 INVX20>INVX16, 00131 INVX16>INVX12, 00133 INVX16>INVX12; pins/nets equal.
PASS  fan-out (own trace.py): only flop CK pins, one level: 25 / 24 / 40 / 40. No SRAM CLK, no clock gate.
PASS  st_pro1 = before.v for 1175 clock cells (cell and nets) and for all 19112 clock pins (nets).
PASS  hand commands in the logs in this directory (parent_*, apr.log.clkswap; 361 lines): 32 SRAM pairs (CLKINVX4+NOR2X4, V7_PAIR, before CTS), 4 swaps, 5 flops to DFFQXL with CK attached: era_reg_0__3_, wf_reg_2__14_, jrun_reg, wf_reg_4__14_, fa_reg_0__8_. No other edit on a clock cell.
OPEN  final SCE_pr.v clock cells = after.v; SDF/GDS/reports from the state after the last swap at 1.56; SRAM low pulse; sign-off; geometry; tests; package + report; COOL fetch live9 + ADFP view (on main's word).

## Frozen files (16:21-16:30), host2 keep/v74_Aq_142f56_1.56_full, SHA256SUMS de5e37c8: all sums OK; netlist, SDF, GDS, DEF, reports = host1 export
SCE_pr.v d628cf0d, SCE_pr.sdf 78258d18, SCE.gds 1ab9f6fd, geometry_final.def dffe3686.
PASS final SCE_pr.v = st_clkswap_after.v except 11 ANTENNA cells not written; 1239 clock cells (incl. 64 pair cells) differ from st_loop0/1/pro1 only in the 4 swaps; 19112 clock pin nets equal.
PASS out/swaps/swaps.txt: 4 swaps with reasons; my fan-out counts equal (25/24/40/40).
PASS reports after last swap: DRC 0, connectivity 0, antenna 0, checkPlace 0, pulse width / clock period 0 (2.90 and 1.56). 1.56: setup reg +.001, clock gate +.016, out +.155, hold +.106 at uncertainty 0 (+.006 at sign-off 0.1); SRAM low .929 (limit .895); SRAM CLK>Q max [lib value] (limit 1.550). 1.54 does not close (-.019).
PASS die 2301.84 x 1491.99 = 3,434,322.262 um2 (DEF = summaryReport).
NOTE 8 ERROR lines in apr.log = path groups already absent: harmless.
NOTE report's hand edit list must follow all_edits_w142.txt: data ecoChangeCell, input pin exchanges, 1 ecoDeleteRepeater (FE_OCPC9346_wcen), cell moves, wire edits, 5 DFFXL>DFFQXL.
OPEN: PrimeTime/ICV/sramgeo/railtrace/Formality/tests of the peers, package + report, COOL live9, ADFP view.

## Package and report (16:36-16:41), host2 v7pack77/v_A_q work/pkg
VOID (moved-cell count 106 wrong, my check missed it; now 102, max 36.53 um) PASS ADFP home candidate 91105da4 (65 files, manifest OK), COOL 0ffd3d07 (4 files), report a2212ee5 5 pages, kit 6ae2686f. GDS/netlist/SDF/reports in it = freeze folder. SCE.v, 02_SYN, 03_GATE same hashes as v13. design.spec 594370.00/208029.50/92721.72, 3434322.262, DRC 0, LVS pass (same reading as v13).
PASS package database (path-independent re-save) restores; netlist, SDF, reports equal; restored GDS DRC clean + LVS SRAM-only.
PASS report counted by me: AxT 3.18436e11, -17.43 %; 36 resized + 2 type changes + 21 input exchanges + 1 buffer removed; 6+6 nets; 5 DFFQXL; 15 DLY (11 on i_in_data); optimiser 107 clock resizes (104 INV, 2 TLATNCA, 1 CLKINV), 8 new; 134 clock gates; 69,662 std cells; CLK>Q [lib value] PTR_3 Q[5]. Shortened text: no false sentence found; reset sentence equal in meaning; no private data.
PASS (16:42) valid set: ADFP home 5399964a, COOL 811908a1, kit fb258736, PDF 3f9347f7. See differences to void set below / in run log.
PASS (16:49) tests read, FILES.txt, md5 d628cf0d/78258d18: PAT0-5 10 ps + 1 ps 12/12, 0 violations, max delays 24 builds; X after reset 0 on outputs/CEN/WEN/A; X margin .072 (limit .030); xgate 39/39; SRAM pin runs 19/19; resets s z r y 15/15, x 0/15 explained as in RULING_forcedX (one gate U1872, constant 1; packed netlist is the unmodified d628cf0d); low pulse .924 (limit .887); sweep = report (1.556 / 1.554 / 1.552).
PASS (16:50) sign-off SUMMARY host2 /var/tmp/v7/sign142/sign/v74_Aq_142f56 (GDS/netlist md5 equal): all lines PASS, DRC clean, LVS raw FAIL = SRAM ports only (0 nets/instances), pair rule 32/32, 4 swaps, 0 other hand changes on clock cells, 12 sims PASS. (/var/tmp/v7/sign/... SUMMARY has FAIL lines only because it was a DRC/LVS-only copy without the other files.) Formality 19518/0. sramgeo PASS.
PASS (16:52) home rehearsal 0 fails, CHECK73 PASS, kit fb258736. User told of the 4 swaps incl. 00133 (main's word, ~16:55), answer: he leaves it to main's judgement. Main believed the report calls the permission "our reading"; it does not (same sentence as v13): corrected to main, no veto.
OPEN: COOL live9 + ADFP view at 17:05, part B + SHA_A.
PASS COOL live9, START 17:04:45, END 17:05:08, limit 17:34:45. 365 entries, new only 1001927 / 1001947 (TA: any change = new version number on both COOL and ADFP; v14 is a new number on both: met). No text changed or gone. Deadline 23:59:59, open. updated_at 14:40:28 (as at 15:00). Last attempt 11 = v13, 1,227,595 B.
OPEN: ADFP view, part B + SHA_A.
