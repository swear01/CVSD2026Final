RULES: PASS for gu_p72mt (submission name v8), only for these two files:
- ADFP: gu_p72mt_vm.tar.gz -> cvsd_hw_team055_final_v8.tar.gz, 47,896,776 bytes, sha256 e67cacf433104f57e34e81d1d777477724396addb2eeaf99605ab780ab9c40ca
- COOL: team055_final_v8.tar.gz, 1,221,475 bytes, sha256 c498b92eed8aa7a3316240c80a51f8efedd72f25cca3f34bebbfe2abd42dafae
Valid for a submission of BOTH until 2026-12-23 06:48:00 (COOL fetch 06:19:51-06:20:16, ADFP view 06:19:04-06:19:47).
Basis: CHECK_gu_p72m_1.64.md. Part B relayed by 779b7e91 as screen text, not seen by me on ADFP: ALL_DONE 06:25:25 fails 0, 43 PASS (home also 43), 24/24 simulations, SDF 18/18, 65 files, 14 of 14 regenerated, products 608190.00 / 212866.50 / 99743.16, files.sha256 70e92cea...b39f51, archive hash also by hand, kit a1848deb.
SCE.gds SAME_ORDER_DIFFERS, point closed. cmpfile.py read by me: this state is only printed when header, structure set, every element with its count and all layer counts equal the packed GDS; only dates, SCE_VIA numbers and order may differ. Packed GDS sha256 5b9e1000... = input of the ICV DRC and LVS runs on host2 (gu_p72m/drc, gu_p72m/lvs); its content hash computed by me be83e156... = EXPECT. Home gave plain SAME, ADFP another order: harmless.
Second restore: the kit never compares the GDS there, neither at home nor for v7. The GDS in the archive is the one of the first restore. Not a gap in a TA requirement.
By reading, no explicit TA text: tool-inserted DLY hold cells on inputs; re-saved database (N); SCE.tcz size unexplained.
Limits: /homework/cvsd not readable, its time changed 06:00:16; ADFP Discord not read; Q198-Q200 without TA answer.
After the submission: read back names, sizes, hashes, attempt (expected 6); v7 stays on ADFP.
公曆 2026年 M12 23日 Wed 06時27分17秒 CST

## SUBMITTED, read-back relayed by 779b7e91: matches the PASS line
- ADFP placed 06:28:37, 47,896,776 bytes, sha256 e67cacf4...c40ca, 4 common files SAME, v6 and v7 still there (hashes checked), v3 unchanged.
- COOL attempt 6, 06:29:00, submitted, not late, id 10972784, team055_final_v8.tar.gz, 1,221,475 bytes, downloaded again c498b92e...dafae. Attempts 1-5 still in the history.
- GDS on ADFP: content hash be83e156... now printed there, archive GDS byte-equal to that file. The one inferred point is confirmed.
- Both before 06:48:00. Not read by me; the next COOL fetch should include submissions/self (expect attempt 6).
