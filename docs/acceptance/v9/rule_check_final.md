RULES: PASS for gu_q74bmr (submission name v9), only for these two files:
- ADFP: gu_q74bmr-1.58_vm.tar.gz -> cvsd_hw_team055_final_v9.tar.gz, 48,687,061 bytes, sha256 48fd7c60e6ab8a580f56764e1a0224962491c6a4b5318207e81a9d889ab130bf
- COOL: team055_final_v9.tar.gz, 1,234,015 bytes, sha256 a9c751e55ae535ba69907766bad990dec8d79ae4c5da1415864863e3d53a8a5a
Valid for a submission of BOTH until 2026-12-23 07:27:09 (ADFP view 06:57:09-06:57:20, COOL fetch 06:57:48-06:58:14; nothing new or changed).
Basis: CHECK_gu_q74bmr.md. Part B relayed by 779b7e91 as screen text, not seen by me on ADFP: ALL_DONE 07:01:29 fails 0, 43 PASS (home also 43), 24/24 simulations, SDF 18/18, 65 files, 14 of 14 regenerated, products 603880.00 / 211358.00 / 95413.04, die 3496078.200, files.sha256 0507e70d...a734, archive hash also by hand, kit 8744283b.
SCE.gds SAME_ORDER_DIFFERS: content hash printed on ADFP 81f63102... = my own hash of the packed GDS = EXPECT; packed GDS = file of ICV DRC and LVS. Closed.
TFIPC 8 instead of 7 per post-layout run: closed. Home run has 8 too (12 of 12 logs). Read in SCE_pr.v: six flip-flops with an unused output and u_dp, as before in kind, the added one is farr7 u_kg in dp, unconnected output port FE_DBTN0_n181. u_dp leaves three outputs and one input (FE_OCPN91_Xp_0) open. Each of these five names occurs only in the port list and its direction line, so nothing inside uses or drives it: ports left over from the optimiser. No function touched: Formality 20,564 / 0, LVS 0 unmatched, all simulations pass.
By reading, no explicit TA text: net rename in the database; DLY hold cells inserted by the tool on inputs; clock cells resized / added by optDesign; re-saved database.
Limits: /homework/cvsd not readable; ADFP Discord not read; Q198-Q200 without TA answer. Report wording "two post-route passes" imprecise (two at each period), not blocking.
After the submission: read back names, sizes, hashes, attempt (expected 7); v8 stays on ADFP.
公曆 2026年 M12 23日 Wed 07時04分16秒 CST

## SUBMITTED, read-back relayed by 779b7e91: matches the PASS line
- ADFP placed 07:05:58, 48,687,061 bytes, sha256 48fd7c60...b130bf, 4 common files SAME, v6, v7, v8 still there (hashes checked), v3 unchanged.
- COOL attempt 7, 07:06:24, submitted, not late, id 10972895, team055_final_v9.tar.gz, 1,234,015 bytes, downloaded again a9c751e5...3a8a5a. Attempts 1-6 still in the history.
- Both before 07:27:09. Not read by me; the next COOL fetch should include submissions/self (expect attempt 7).
