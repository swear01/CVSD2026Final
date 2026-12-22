# v71p_70 (1.74 ns, plain, no pairs) - part 1, checked 2026-12-23 05:09-05:12, no fresh fetch yet
Files: host2:/var/tmp/v7/keep/v71p_70_1.74 (SHA256SUMS all OK), apr/v71p_70/DBS, sign/v71p_70.
| Item | Result | Evidence |
|---|---|---|
| Clock cells unchanged after CTS | PASS | st_cts.v (parent v71i_70) vs SCE_pr.v: 1182 clock cells, 0 gone / new / type changed; 20,243 clocked cells, 0 clock nets changed; 32 SRAMs driven by INVX8/12/16/20; no eco command in apr.log |
| Target slack 0 in final database | PASS | final.dat/SCE.mode setup 0, hold 0. pr.dat, pr_best, ctsopt still 0.035 / 0.01: only final.dat may be packed |
| Path groups and slack adjustments removed | PASS | reset before sign-off; path_groups.rpt empty; positive adjustment allowed by A65 #993690 |
| reset_clock_latency removed nothing | PASS | update_io_latency false; latency.sdc 0 bytes in cts, ctsopt, final |
| Same settings for reports, SDF, database | PASS | one sequence: CYCLE 2.90, unc 0.1, SI on, propagated, 1 ns I/O, views av_max / {av_min av_max}; period 1.74 / unc 0 clock only created after SDF, save and GDS |
| insertion_delay | PASS | before CTS only: icen 0.15, wq -0.10, q -0.08, qr -0.05, 34 output flops; A179-3, A73; no sink_type |
| Timing at 2.90 | PASS | setup +0.142, hold +0.010, 0 violations, DRV 0 |
| Pulse width, period | PASS | clean at 2.90 and 1.74; low 0.901 |
| Innovus DRC, connectivity (-type all, no -noAntenna), antenna | PASS | 0 / no problems / no violations |
| ICV DRC / LVS | PASS | CLEAN; 0 unmatched instances, nets; raw LVS FAIL only on SRAM black-box ports, classification PASS |
| DLY cells on 18 i_in_data bits | PASS, by reading | 20 DLY cells, all FE_PHC (inserted by optDesign hold fixing), data pins only. A43-2 #989258 allows buffer insertion by the tool. Not the hand-made input alignment of Q198 (open) |
| Die area | 3,428,046.408 | summaryReport |
| Post-sim at 1.74, 10 ps and 1 ps | 12/12 PASS, 0 timing violations | sims.txt; PAT2 29538 + PAT5 31281 = 60819 cycles -> 105825.06 ns. SDFCOM_UHICD warnings accepted by A107 #998057 (top-level output ports) |
| Sign-off summary (keep/v71p_70_1.74_sign) | PASS, agrees with my own checks | SUMMARY.txt, clkcheck.txt, ck_changes.txt empty |
Formality: SUCCEEDED, 20,601 pass, 0 fail (fm.log).

# Part 2: package (2026-12-23 05:15-05:20)
ADFP e9fe34b5..., COOL 55fbd5ed..., submission names v7 = same bytes.
PASS: hashes; tree as p.30 / p.33; COOL files byte-equal to ADFP; RTL, 02_SYN, 03_GATE, filelists byte-equal to v71i_70 (checked earlier); filelists = kit with the SRAM line enabled; netlist, SDF, GDS, all reports and every file of final.dat = the sign-off layout; only final / final.dat, target slack 0, SDC 2.90 / 0.1 / propagated, no path groups; design.spec labels = kit, 60819 x 10 / 3.5 / 1.74 and area correct; report 5 pages, English, single column, four parts, layout and DRC/LVS pictures, clock and delay-cell text true.
UNCERTAIN, needed before RULES: PASS:
 U1 A171 #1000335 （原文略，見課程討論區 #1000335）. Our ADFP check regenerates reports, SCE_pr.v, SCE_pr.sdf, synthesis netlist, but does not export the GDS and does not compare SCE_syn.sdf. Add both.
 U2 regen.tcl changes the hold view to {av_min} before write_sdf; finish.tcl uses {av_min av_max}. Remove that line (ann. 559221, same settings).
 Packed files carry host host2 in the header. Equal content regenerated on ADFP = PASS by reading; literally safest is to pack the files written on ADFP.
Report, to correct (no rule veto):
 R1 cycle split 13,068 + 10,006 + 31,870 + 3,641 + 2,240 = 60,825, not 60,819.
 R2 "both fixed by the 32-bit ports": the ports fix 2 x 6,016 = 12,032 and 2 x 4,992 = 9,984.
 R3 std cells without fillers and antenna: 72,477 in summaryReport, report says 72,476.
 R4 evidence for 149 photographs, 776 images, 1,165 input-timing runs, reset in every state: not seen by me. (My earlier v71i_70 check passed the same text without this.)
Open: 18 package simulations, ADFP result, forced-X and reset cases, names/account, fresh fetch.

# ADFP assembly plan (main, literal reading of A171), checked 05:22
No conflict with A171, p.30, p.33. Also: A188 follow-up #1000863 (12/21): identical results reproduced by the single-session flow on ADFP -> （原文略，見課程討論區 #1000863） So the already checked package is an allowed fallback if everything reproduces identically (named for synthesis files; for APR files by reading).
Conditions (final version, agreed with main 05:23):
1. Synthesis: submitted syn.tcl, one DC session, original search_path (A173, A188-2). If the VM netlist differs from ours in more than date lines or pure order: stop. Then only reports and SDF are regenerated from our netlist (A93 #997056, A188 #1000863).
2. Layout: ONE Innovus session restores the packed final.dat and writes reports, netlist, SDF and GDS with one setting: CYCLE 2.90, uncertainty 0.1, SI on, propagated clock, views {av_max} / {av_min av_max}. The packed final.dat stays in the archive; no new database is saved. A171 #1000335 names the APR database as the restored object. It must be byte-equal to the checked one (e9fe34b5... archive) and restore from the unpacked final archive.
3. Order-only differences are accepted after a structural comparison: netlist = same modules, instances, cell types and pin-to-net connections; SDF = same instances, arcs and values, no value rounded or ignored; GDS = same cells, layers, shapes, references, texts; reports = same numbers. Ignored lines: only date, host, path, tool header; list them. Any other difference: stop.
4. Names: both summaries unzipped (A153), SCE.geom.rpt (25.1 writes SCE.drc.rpt), folder 04_APR/Report/ (p.30).
5. Corrected PDF final before assembly. SCE.v, rtl_sim.f, design.spec, team055_report.pdf byte-equal in ADFP and COOL archive (p.33).
6. The 24 simulations run on the files of the final archive, original testbench, only PERIOD changed.
7. No submission name in the home directory before the submission (p.32: collected automatically).
8. To me: file list with sha256, comparison output with the ignored lines, verdict.txt, result.txt. Logs kept until grading ends (A196). One Innovus run at a time on the VM.
Fallback, only if the assembly on the VM fails: our own package, provided ADFP reproduced everything identically (#1000863; for layout files by reading).
packed final.dat, already checked: target slack 0 / 0, no path groups, SDC 2.90 / 0.1 / 1 ns I/O / propagated, latency files 0 bytes, all files = sign-off database. Open: restore from the unpacked archive on ADFP.

### Update: synthesis script and evidence form
- Condition 1, script: kit syn.tcl (67feb3fb...), SCE_dc.sdc (6ab51d89...), flist.sv (61abde1b...) are byte-equal to host2 syn/v71b_2.30u0.40i0.35/02_SYN. Netlist 2a64957f... and SDF 80b77e72... of that run are byte-equal to the packaged 03_GATE files. PASS. The VM result itself is still open.
- That run's 01_RTL/SCE.v is f074f85f..., the packaged one 0178c7fb... (known difference: DBG block and timescale). The VM run from the packaged RTL must therefore give the same netlist; any difference beyond date lines or order = stop.
- Condition 8, evidence: read on the ADFP screen as text; no files leave ADFP. Tables: file count, one sha256 over the sorted list, archive sha256, sha256 of each regenerated file, unchanged files against the kit list (differences only), each comparison with count and patterns of ignored lines, verdict.txt. Full logs stay on the VM until grading ends.
- Order accepted: regenerate, compare, assemble, unpack the final archive in a new directory, then simulations and restore on those files.
- Final verdict still open: VM archive evidence, corrected report, fresh COOL fetch (at most 30 minutes old).

### Update: evidence for the report numbers (packager's log paths, read on host1)
- Tested RTL: the five sources (rtl.md5) are token-identical to the packaged SCE.v (rtlcmp.py; comments, timescale and DBG block ignored).
- 776 images / 1,165 varied-timing runs: COUNTS.txt and logs agree, 0 fail. PASS.
- Cycle split: logs give output 5,201 per image. The bench counts 200 idle cycles after the last word plus 1 offset (tb_ver.sv line 80, cyc 29539 against official 29538); 5,000 each, total 60,819. PASS.
- Reset: 882 + 144 + 792 complete runs after reset, 0 fail; states 1-5 and 7 directly, input by fixed-cycle resets. The RTL directory of these runs (f71b) is deleted, so I rerun them on the packaged SCE.v (rerun/reset.txt).
- 149 photographs: result file has 149 + 2 official, all PASS, means 48,156 and 32,558 as in the report. No simulator logs; rerun of v7.1 on the packaged SCE.v (rerun/photo.txt). The v6 mean rests on the result file only.

### Ruling: two files differ after the restore (05:30; output of the comparison NOT yet seen by me)
Reported: SCE.gds same shapes, vias renumbered, VDD/VSS labels on METAL1 rail instead of METAL8 ring. summaryReport.rpt same counts/areas/lengths, top ports and one ANTENNA cell listed differently.
- No rule found against either difference. A16 #984078: LVS result is taken from SCE.conn.rpt / SCE.geom.rpt, die area from the summary report. N (no post on label layer or via names).
- This amends condition 3 (texts had to be equal) for these two labels only.
- Regenerated GDS in the archive only if its content hash = the version with ICV DRC clean and LVS at home, with only the known SRAM black-box port differences: PASS once seen.
- "If LVS differs the packed GDS stays": UNCERTAIN = veto until resolved. A171 #1000335 requires all required deliverables regenerated on ADFP, and SCE.gds is one. The fallback (#1000863) needs identical reproduction, which would then not hold for the GDS.
- Content hash: via names replaced by via content (layers, shapes), never dropped; placements, all layers, all texts with layer and position included; only dates ignored.

### New package v71p_70_v2 and restore evidence (seen by me 05:33-05:36)
- ADFP 382146ad..., COOL 93957451..., kit 219718df..., PDF 24b1e046... hashes confirmed. Unpacked against the checked version: only team055_report.pdf differs, in both; PDF identical in ADFP and COOL.
- PDF text diff: R1 (10,000 output), R2 (12,032 / 9,984), R3 (72,477) corrected; critical path sentence and 0.887 ns wording clearer. PASS. Not final until my rerun ends.
- Restored GDS a35e4e6b...: ICV layout.gds of DRC and LVS is that same file. DRC CLEAN. LVS summary identical to the packed GDS (31/82 SRAM black-box ports, 0 other). Only text counts differ from packed: 2 supply labels. PASS.
- cmpfile.py: via names replaced by via content in definition and references, texts and placements included, only dates ignored; same script in the kit; hash in EXPECT = tested GDS. PASS.
- labels on wires of their own nets: labels.py read, result 2 PASS.
- summaryReport.diff: port lists and "Pins in Netlist without timing lib: ANTENNA A 1" only. PASS.
- Home run: netlists, SDFs, STA, geom, conn, antenna, synthesis reports SAME (post SDF in other order). It stopped, as designed, on the two files (EXPECT was added after it).
- final.sh: any difference stops before assembly; the "packed GDS stays" branch does not exist. PASS.
- 18 home simulations of the earlier package: RESULT.txt 18 PASS, 0 timing violations; only the PDF changed since. PASS.
- To ask on the VM: proof of SDF annotation (sim.sh counts only errors).

### SDF loading (05:36)
- VM part A (relayed by 779b7e91 as screen text): 6/6 03_GATE and 6/6 05_POST "SDF annotation completed", right files. Part B: same count to come.
- Same warnings in all 12 home logs. UHICD: top-level output ports (o_in_ready, o_out_data), accepted by A107 #998057: PASS, E. SWC: our summary: the delays are annotated all the same; no prohibition found (only mentioned in the Q32 thread #987917): PASS, N.
- Restore: home check "restored, all written" PASS, which includes no line starting with **ERROR.

### ADFP part A (relayed by 779b7e91 as screen text, 05:37): PASS
Package e9fe34b5: 18/18 simulations, no timing violation; cycles x period = design.spec in all three stages. Synthesis from the packed SCE.v on ADFP: netlist same as packed except // comment lines, slack max 0.29 / min 0.07 MET, area 3342352.674344 equal. Condition 1 met for the netlist; SDF comparison follows in part B.
Part B (package 382146ad, kit 219718df) started 05:37:18, estimated end 06:05.

### My reruns on the packaged SCE.v (0178c7fb..., same in package 382146ad), finished 05:38:11: PASS
- Reset (rerun/fast.txt, logs rerun/fast/*.o): 882 + 144 + 792 = 1,818 complete runs after a reset pass, 1,818 aborted runs without error, 0 FAIL, 3,636 of 3,636 lines.
- Photographs (rerun/photo.txt): 149 + 2 official, 151 of 151 PASS, identical line by line to res/v71.txt; mean 32,557.9 = 32,558 in the report.
- Both report sentences stand; PDF 24b1e046... is final from my side.
Open: part B, fresh fetch (COOL d3aa8bc2 into live2, ADFP 779b7e91; both ordered for 05:55), then the final line.

### COOL file prepared + STEPS.md (05:40)
SUBMIT_COOL_v7_v71p_70_93957451/team055_final_v7.tar.gz: hash, 1,190,907 bytes and 4 files confirmed. Names per #1000605, first member per #994082, ADFP archive in the home directory (slides p.32). STEPS.md: no rule broken. Asked for: SHA_A must equal the hash in my final line; check the clock (fetch start + 30 min) directly before 2.2 and 2.4.

### X start-up test on the final netlist (host4 xg_03895d8b62_3521170, read 05:46): PASS
- md5 of its SCE_pr.v cde9e3a2... and SCE_pr.sdf 56743a78... = files in package 382146ad.
- 39/39 PASS, viol 0, out words complete. 24 runs with X forced on 30 registers until the first burst, 15 without. The 14 image/size pairs run both ways have equal cycles.
- SDF: IOPATH, setup/hold, width, period 100 % annotated. Period 1.74 confirmed from the clock grid (first-burst times differ by multiples of 1,740 ps).
- Limit: 30 of 35 bits forced; retry5[3,6,9,13] and gr5[0] have no matching flop name in the netlist (mk.log "absent"). Not a rule point.

### Packager's correction: SRAM-input monitor (05:50)
- His earlier "monitor clean" was wrong (not compiled). New run on PAT0: RTL, GATE, POST pass; o_in_ready / o_out_valid 0 from the edge after the first reset edge.
- X on WEN/address at the edges before the reset (last 2.723 ns, reset first sampled 3.48 ns): PASS, E. A191 #1000977 (12/22): （原文略，見課程討論區 #1000977）; A142 #999692.
- His monitor counts only edges with rst = 0. Edges during the reset: own run rstmon_all.sv -> rstmon_all.txt (host2:/var/tmp/v7rules_mon, to be removed).
- Own monitor, all edges, POST PAT0, packaged files (rstmon_all.txt): PASS, 15,874 cycles, 0 violations. All 32 SRAMs: last unknown WEN / address at 4.381-4.515 ns = the SRAM edge that belongs to the first reset edge (i_clk 3.48 + clock tree). From the next edge on, still in reset, always known. Exactly the case of Q142-1 -> A142 #999692 and A191 #1000977: PASS, E.
- During reset some SRAMs see WEN not 1 at one or two edges after that, i.e. a write at a known address. Defined control, allowed; contents are X at power-up anyway and all patterns pass.
- Scope: POST, PAT0; reset sequence is the same for every pattern.
- Home rehearsal of the kit 219718df (host2 kit71p.run verdict.txt, read 05:55): fails 0, 24/24 simulations, second restore equal, 71 files, 14 of 14 replaced, COOL files byte-equal, products = design.spec. PASS. (Its archive c3594980 is the home one, not for submission.)

### Fresh COOL fetch live2 (05:55:00-05:55:25, 13 requests HTTP 200): PASS, compared by me 05:56
Checksums OK. Byte-identical to live1: announcements (last 559810, 12/21), assignment list and 429161 (due and lock 12/23 23:59:59, open, updated 12/21, extensions tar.gz/gz), topic list incl. last reply times, topic 544882 and its full view (360 entries, last reply 12/22 16:53:40Z = #1001610, no answer), folders, modules, slides v2, kit v3. So all rulings based on live1 stand. Other topics were not fetched again; the topic list shows no newer reply in any of them.
Valid until 06:25. Open: ADFP pages (779b7e91), part B.

### Fresh ADFP view (relayed by 779b7e91, 05:55:19-05:55:25): PASS
Nothing new or changed against 04:48-04:54. Not readable for our account: /homework/cvsd (same time and size as before). Not searched by name this time: /path/to/share/cad, /path/to/share/tool; depth limit 4-5. ADFP Discord not read (as before). No course notice page on ADFP; notices are on COOL.
### Part B, interim 05:56 (relayed): 0 fails
Restore, export, all comparisons, assembly (71 files, 14 of 14 replaced, 4 COOL files byte-equal, die area), second restore: PASS. Open: 24 simulations, SDF counts, last lines with archive hash and size.

### Unknown o_out_data bits while o_out_valid = 0 (2069d01c, reported 06:03; applies to gu_p72mt too): PASS
v7.1 RTL, 109,696 output words: 0 unknown bits with valid = 1; unknown only before the first valid word after power-on. Final slides v2, our summary: the valid output has to be 1 whenever the data output is (final_v2.txt lines 432-433). No TA post asks for known data then. His logs not opened.

# FINAL: see FINAL_v71p_70.md. RULES: PASS, 06:04
