# v10 = gu_s72f58 (v7.3 RTL v73_i12, 72+72 rows, 1.58 ns)
RULES: PASS, 2026-12-23 09:31:02, valid until 09:52:11 (ADFP view start 09:22:11; COOL fetch live5 start 09:22:45, read by me)
Only for these two files:
- ADFP: gu_s72f58-1.58_vm_r2.tar.gz, 47,215,217 B, sha256 0b0afdbc3c743d6dc5197790d98065e92ac704ab37d2179e52b1cc55f39a497b (files.sha256 e12984d5f9ad58f944e271799fda51844ab76064eb22c4819f4a2cb53923af86)
- COOL: team055_final_v10.tar.gz, 1,198,408 B, sha256 651a53bc9a3b5caaaced0487aa67dfa61340994fa69eb76f1cf0810f8c1ce024
NOT to be submitted: gu_s72f58-1.58_vm.tar.gz 3248733707d9...
Seen by me: everything in CHECK_v10_v73.md, the COOL archive, the ADFP candidate of the kit, repack.sh, live5.
Relayed by 779b7e91 (I have no access to ADFP): part B 45 PASS / 0 FAIL, 30 sims, GDS content hash dcc67a34 = signed; repack: only the PDF differs, 4 COOL files byte-equal; ADFP hash and size; ADFP view.
TFIPC: 15 per GATE, 17 per POST run, same at home. All open pins are outputs: 15 flops without QN; in POST also 8 unused output ports of farr7 (6) and dp (2). No open input in either netlist. Harmless.
Known and accepted: own SRAM limit [lib value] exceeded ([lib value]), named in the report; border check proof is by hand.

## Submitted and read back (relayed by 779b7e91), equal to the PASS line, inside the limit
- ADFP placed 09:31:49, /path/to/share/home/(course account)/cvsd_hw_team055_final_v10.tar.gz, 47,215,217 B, sha256 0b0afdbc...; v3, v6-v9 still there.
- COOL attempt 8, 09:32:16, not late, attachment 10973184, 1,198,408 B, downloaded copy 651a53bc... Attempt 8 not yet seen by me: next COOL fetch.
v10 closed. PASS and fetches do not carry over to v11.
