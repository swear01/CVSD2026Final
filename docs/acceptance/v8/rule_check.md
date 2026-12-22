# gu_p72m, v7.1, 72+72 rows, 1.64 (start after the v71p_70 verdict)
Sign-off: host2:/var/tmp/v7/keep/gu_p72m_1.64_sign and _full. Needs its own fetch (05:55 fetch valid until 06:25).
## Open
- rc corner without -qx_tech_file: UNCERTAIN. No TA text (searched COOL dump, announcements, final slides). Course mmmc.view (Innovus_Lab.zip, line 3) contains icecaps_8lm.tch, v71p_70 too. Decided by the packager's equality test.
- pairs, clock cell lists incl. parent logs (215 resized), final settings, reports, package, ADFP
- rc corner, 05:55: RESOLVED by reading (N). Seen on host2: SDF of package, reference restore and restore with icecaps_8lm.tch have the same sorted content (1,113,134 lines, a2f2d7f4befc; date/version/program lines left out); setup +0.308, hold +0.010, 0 violating paths in both; extraction in both logs "-effortLevel low [Extended CapTable, RC Table Resistances]". The .tch (b933c62e...) = course file (Innovus_Lab.zip) = the one in v71p_70. New database gu_p72m_tch/DBS/final.dat: viewDefinition.tcl has the -qx_tech_file line.
- New name gu_p72mt. Old gu_p72m package 88a2a1a0 / ca9105d9 is NOT to be submitted.
- To check: new final.dat against the signed-off one: only the RC corner lines and the .tch added; final settings in the new database.
- 05:57 database compare (host2 gu_p72mt_dbcmp.txt read): new save rewrites binaries, signatures and storage form; text parts equal except RC lines, history, signatures. My literal condition replaced: a fresh session restoring the PACKED new database must give all signed-off outputs, settings equal, no **ERROR, ICV on the archive GDS unless GDS equal incl. labels. N (no TA text on re-saving). Unexplained: SCE.tcz 1,713 / 3,065 bytes.
## gu_p72mt package, first look 06:02 (layout part waits for the v71p_70 verdict)
- Hashes confirmed: ADFP 5c67cde9, COOL c498b92e, kit a1848deb, report c76607cd. HASHLIST OK. RTL, SCE_syn.v, SCE_syn.sdf byte-equal to v71p_70. File tree equal except the netlist storage form. 60,819 x 1.64 = 99,743.16 = design.spec.
- gu_p72mt_fresh.txt read: 18 PASS, all outputs SAME (SDF order differs), GDS incl. labels SAME, settings as asked, 0 **ERROR in both logs. The replaced database condition is met.
- Open: SCE.tcz unexplained (not blocking, fresh restore equal), layout part, report text, PrimeTime 1.64, xgate, home rehearsal, ADFP, own fetch.

## Part 1 + 2, layout and package, checked 06:01-06:04: PASS (not the final verdict)
| Item | Result | Evidence seen by me |
|---|---|---|
| Files | PASS | keep SHA256SUMS OK; package GDS, 7 reports, SCE_pr.v e92aabd3, SCE_pr.sdf 6400d73c = sign-off; RTL and synthesis files = v71p_70 |
| Pairs | PASS, E (A129 #999236, A161 #1000298) | 32 x CLKINVX4 > NOR2X6 (inputs tied), addInst / detach / attach 32 each, last pair line 1234, clock_opt_design -cts line 1254 of apr.log; own pair per SRAM |
| Clock cells after CTS | PASS by reading (gu_n68 ruling, A43-2) | st_cts / st_route / SCE_pr compared: 0 gone, 0 new, 215 type changes (206 INV, 9 ICG), all between st_route and st_pr (3 optDesign -postRoute); 0 eco / swap / delete commands |
| Temporary settings | PASS | targets 0.035/0.01 -> 0/0, groups reset, original SDC reloaded (line 20710), propagated, then save final (21204), reports, SDF (21697); P clocks only later for own checks |
| reset_clock_latency -source | PASS | update_io_latency false, latency.sdc empty |
| Final settings | PASS | 2.90, 0.1, propagated, SI, av_max / {av_min av_max}, no exceptions |
| Timing | PASS | setup +0.308, hold +0.010, 0 violating; pulse clean at 2.90 and 1.64 |
| DRC, conn, antenna, ICV, Formality | PASS | 0 / none / 0; ICV clean, LVS only black-box ports; 20,601 / 0 |
| Post-sim 1.64, 10 ps + 1 ps | PASS | 12/12, 0 violations; xgate 39/39 viol 0 on md5-equal files |
| DLY cells | PASS by reading | 13, tool-inserted (hold), on i_in_data |
| Report PDF | PASS | whole text read; numbers recomputed: score 3.45317e11, -10.46 %, times, area, cell counts 73,084, 158 ICG, 215 = 206 + 9. True only if v7 (v71p_70) is submitted first |
Not repeated here: all-edges SRAM monitor (same RTL and reset as v71p_70). 13x3 resets and PrimeTime +0.022: reported by main, logs not opened by me.
OPEN: home rehearsal, ADFP part B, v7 submitted first, own fresh fetch, submission names v8.
- 06:04 logs read: PrimeTime 1.64 on md5-equal files, all arcs annotated, 0 failing, worst +0.022, I/O 1 ns, uncertainty 0 (own measurement, not sign-off). 8 DES-002: SDF names DIODE_1..8/A (ANTENNA cells left out of SCE_pr.v by -excludeCellInst); inputs without a timing arc, so only 8 wire delays to diodes are skipped. Harmless; v71p_70 has the same (12).
- 13x3 resets (host4 g2.p72m): s, x, z 13 lists each, 42 complete + 36 aborted runs, 0 FAIL, 0 violations; SDF loaded in s and x, z = zero delay without SDF. PASS.
- ADFP part B started 06:02:48.
- v7 (v71p_70) submitted 06:07:26 / 06:08:03: the report's row "Submission (v7, same RTL)" is now true. Next name: v8.
- 06:12 home rehearsal read (home_verdict.txt). xgate 39/39 and resets already seen by me.
- ADFP view for this submission (relayed): until 06:19:47. One change: /homework/cvsd mtime 04:00:32 -> 06:00:16, not listable for us (group cvsd-ta only). Not a notice to students: we have no access to it. Fits a scheduled collection (unproven). No other change; /path/to/share/cad and /path/to/share/tool searched by name: none. Not blocking, named as a limit.

## Fresh sources and prepared COOL file for v8 (checked 06:20)
- COOL fetch live3: 06:19:51 to 06:20:16, 14 requests, all HTTP 200, SHA256SUMS OK. All 14 comparable files byte-identical to live2; discussion 360 entries, none added, changed or removed; no reply to #1001610. PASS.
- submissions/self: attempt 5, 2026-12-22T22:08:03Z, submitted, late False, team055_final_v7.tar.gz, 1,190,907 B. PASS.
- ADFP view about 06:19 (from 779b7e91): only change is mtime of /homework/cvsd (06:00:16), not readable for us. Limit, not blocking. Exact start time not given.
- SUBMIT_COOL_v8_gu_p72mt_c498b92e: 1,221,475 B, sha256 c498b92e...dafae, 4 files. STEPS.md is the v7 procedure with v8 names, marked NOT RELEASED. PASS.
- Validity limit used: 06:48:00.
- OPEN: end of part B, ADFP archive size and sha256.
- ADFP view times from 779b7e91: command sent 06:19:04, END 06:19:13, /homework stat again 06:19:47. Limit 06:48:00 stays (inside 30 minutes of 06:19:04).
- Part B ended, all points closed: see FINAL_gu_p72mt.md
