# FINAL v15 = v80c_Uz_150f56, 1.56 ns, 2026-12-23 
COOL e0bf4f7bc7d486fbc2049eee725f7fe100a375faf0bc5cc45413933a71d45088, 1,275,470 B, team055_final_v15.tar.gz
ADFP archive: made by part B; ca26aeecfb30bfabfeb8406cdb372806f47d76ed4c1cb9404020c1409b8dcd98, 48,886,883 B. (home candidate f87b53f7..., 48,841,098 B; ADFP regenerates it, so the hash will differ)
DONE: layout folder seal f7a1c206, 1 clock swap, edit chain, geometry, stripes, SDC, Innovus reports, PrimeTime 3 / 6 digits, ICV, Formality, 12 official sims, report 8248eb77, both packages (CHECK_v80c.md).
OPEN
[x] home rehearsal PASS 18:49:36, fails 0; GDS content hash 3915fce600c0 (part B must give the same)
[x] 2069d01c complete, FILES.txt 57836dcf, 0 violations
[x] part B 45 PASS, 0 FAIL (relayed), archive ca26aeec
[x] COOL live10 READ BY ME: START 18:54:53, limit 19:24:53, sums OK, every request 200. 365 entries, 0 new, 0 changed, 0 gone against live9; announcements, assignment, files byte-equal; deadline 2026-12-23 23:59:59, not locked, attempts unlimited; updated_at 14:40:28. v15 = new version number.
[x] ADFP view (relayed, 779b7e91) 19:05:05-19:05:11: no new notice or file, only /homework/cvsd time 19:00:10 and our v14 (8f7320ef); no v15 there
[x] placed 19:07:10 / 19:07:35, outside the closed times
RULES: PASS given 19:06 for v80c only, limit 19:24:53 (COOL fetch START 18:54:53; view until 19:35:05)
PART B (779b7e91, 18:41:46-18:55:35): 45 PASS, 0 FAIL; ADFP archive 48,886,883 B, sha256 ca26aeecfb30bfabfeb8406cdb372806f47d76ed4c1cb9404020c1409b8dcd98; GDS content 3915fce600c0 = rehearsal; 24 + 6 sims; 73 files, 14 replaced; report 8248eb77 inside. Pre-check 18:55:50: v6-v14 in place, no v15. RELAYED (not seen by me).
v14 attempt 12 SEEN BY ME in live10: 17:15:56, not late, attachment 10977695, team055_final_v14.tar.gz, 1,210,228 B.
SUBMITTED, reported by 779b7e91: ADFP 19:07:10, 48,886,883 B, ca26aeec..., v6-v14 in place; COOL attempt 13, 19:07:35, not late, attachment 10979011, team055_final_v15.tar.gz, 1,275,470 B, downloaded hash e0bf4f7b... Both equal to the PASS values, before the limit 19:24:53.
ATTEMPT 13 SEEN BY ME in live11 (START 19:08:44, complete, sums OK): 19:07:35, submitted, not late, attachment 10979011, team055_final_v15.tar.gz, 1,275,470 B. Announcements, assignment and discussion byte-equal to live10; deadline 23:59:59, updated_at 14:40:28.

## FINAL SUMMARY v15
Submitted: v80c_Uz_150f56 = RTL U_z, period 1.56 ns, sign-off SDC 2.90 ns, 57,691 cycles (PAT2+PAT5, 32 seams), 89,997.96 ns, die 3,502,272.578 um2, A x T 3.15197e11 (v6 3.857e11, -18.27 %; v14 3.18436e11, about -1.0 %).
Read by me: layout and all hand edits from netlists and location lists, one clock inverter swap (01374 INVX16 > INVX12), sign-off (ICV DRC clean; ICV LVS raw FAIL on SRAM black-box ports only, 0 nets / instances), Formality 19,742 / 0, PrimeTime logs, all test logs, report, both home packages, home rehearsal, COOL live10 and live11.
Relayed by 779b7e91, not seen by me: part B on ADFP, ADFP view, placement and hash on ADFP, download hash of the COOL attachment.
Readings of ours, no TA text names them exactly: clock cell swap by hand (#995132, #1001682), inverting pairs chosen to lengthen the clock-low time (#999236, #1000298). Both are stated in the report.
Thin: setup +.001 at 1.56 (PrimeTime), sweep clean at 1.556, violations at 1.554. Paths near 0 are not all toggled by our images: small open risk.
Reserve: v80_Uz_150f56 (home rehearsal PASS, no part B). v14 remains on ADFP; attempt 12 on COOL.
