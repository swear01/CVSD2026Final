# v7.4 RTL seal: v73/j7_njpnir = v74_j4nj_pnir, SEALED 2026-12-23 07:44 (8d10e337, by order of main)
Folder v7/v73/j7_njpnir (read-only), copy host1:/var/tmp/v7/share/v74_j4nj_pnir (same md5s). Built by v7/v73/build.sh from pinned parts (v73/parts/md5.txt):
`TR=1 BT2=12 BUN="dns fs14 gs18" SM=l LV=pnir bash build.sh <new dir>`
| file | md5 |
|---|---|
| top.v | 56d8b8473e5d8e34af575ce5dabb731b |
| dp.v | dd932f27e61813d2f898a5291907f9a1 |
| farr.v | 9670d9d656441ee56574122cc8ca6d7b |
| meet.v | 18c9f3d2343fcaaad567c8f3efe12f43 |
| bt.v | b839903b8d8bc7ec911678741001c768 |

Content: i12 (v7.3) + dns, fs14, gs18, l + bt2 (letters 12) + reset of t + level cuts p n i r (aa88d2b4, mk_lv.py 874f0d32; c8f66e40 gives the same files). NOT in it: letter j, early join, bh, d, 31 SRAMs, s2, q / w, qa/qm select by cold.
Cycles PAT0-5: 15613, 18771, 29037, 18414, 26248, 30464. Photo mean 31,799.4 (149), score 91,300.4 (i12: 91,678.1, -0.412%).

| test | result | by |
|---|---|---|
| 6 patterns with DBG | 6/6 | 8d10e337 |
| photos 151, every join read compared | 151/151, 0 old, smallest distance 6 (5 needed) | 8d10e337 |
| pixel write to join read, same SRAM address, 31 images | smallest 3 cycles, 31 of 31 correct (measured, not calculated) | 2069d01c |
| changed lines of p n i r read against the lines they replace | equivalent; slab-end compare checked for all 1,024 value pairs | 03c2dc04 |
| old reads by the join, 753 runs | 0; smallest F next 6 (5 needed), G next 4 (3 needed) | 03c2dc04 |
| pessimistic X, 20 images | 20/20, 0 known->X changes at flops, 0 unknown at SRAM pins and outputs | 8d10e337 |
| fast simulator: natural 240, synthetic 152, wide 80, fuzz 190 | 662/662 | 8d10e337 |
| 10,002 fuzz images with DBG; photos 149; output bits after reset, 20 images | 0 fail; 149/149, mean 31,799.4, max 41,432; 0 unknown | 2069d01c |
| equivalence RTL against netlist 46f74f86 (SRAMs as black boxes) | PASS, 19,518 points, 0 fail, 0 unverified; planted error (gld without irow[6]) fails at 20 points | 13fc90c6 |
| gate patterns with SDF, 3.5 ns | 6/6 pass, 0 timing violations, 0 SDF errors, cycles as RTL | 13fc90c6 |
| input-gap lines on host6, 10 patterns x 120 runs, MCHK and all DBG checks on | PASS 07:40, 1,200/1,200, 0 messages; every line equal to A + j | 6bfaa0c3 |
| port check on this folder: PAT0/2/5, 14 images, 3 x 6000 forced scans | PASS 07:39, nothing fired | 03c2dc04 |
| full host6 set on this folder, MCHK on | PASS 07:43, 23,719 runs, 0 fail, 0 messages: gaps 1,200, regression 1,730, inj 3 x 263 (6,951 injections), DBG fuzz 20,000; every line equal to A + j. Planted tie-rule and pixel errors caught, late writes in at least 480 of 500 images each; planted il error: result on A open, caught on A + j. No planted error for is7, irf | 6bfaa0c3 |
| 2,000 new fuzz images at each of 32, 31, 17, 8 seams, every join read compared | 8,000/8,000, 2,866,989 reads, 0 old, smallest distance 6 (5 needed) | 8d10e337 |
| X start-up on netlist 46f74f86 (xgate, SDF, 3.5 ns; host1:/var/tmp/v7s3/mk/A_og_xgate.log) | PASS 39/39, 0 violations; synthesis netlist only, each layout netlist needs its own run. Added after the seal (finished 07:43) | b6a3bef0 |
| too early join read (zone-0-only F window with F last) | proved unreachable for i12 and this folder, all scans after the first pass: yosys + z3 induction on the real top.v / dp.v, reset and timing inputs free; controls on i12 fail as they should. ASSUMED, not proved by the tool: (a) with a zone-0-only window all F rows and t lie in slabs 0 and 1, no window is empty (t: 4,080 cases enumerated; rows: by reading and measured, 753 runs per version, on this folder 33.5 M checks, 0 outside, control fires; later proved in steps on the real RTL, incl. first seam, restarted traces and the replay step (03c2dc04); NOT by a tool: the steps are joined by hand, pointers never leave the image and the end of the G chain is a valid position are assumed; see v7/scratch_rot/JOIN_PROOF.md); (b) first pass: input complete, seam count stable after the drain (by reading). Added after the seal | 03c2dc04 |
| distance / needed by formula over all window pairs | F cost next slab 6 / 5, own slab 7 / 5; G cost own slab 5 / 3; G key 5 / 2; pixels own slab 5 / 3, next slab 4 / 2 | 03c2dc04 |
| full regression in VCS, host1 part, sealed files with changes in DBG blocks only (diff in /var/tmp/v7ver/run/full.v74/COPY.txt) | PASS 07:59, 0 failures: X propagation 285, random start with gaps 578, one-edge reset in every state 738, power-on X 120, power-on random 600, reset pairs (X-accurate) 2,704 images, 6 patterns, 176 gap lines in 3 modes. MCHK / JOINCHK print before the first reset only. Added after the seal | 2069d01c |
| full regression, last part: reset pairs with X propagation and with random start | PASS 08:08, 2,704 of 2,704 images each, 0 MCHK / JOINCHK messages after the first reset. FULL REGRESSION COMPLETE. Added after the seal | 2069d01c |

Results on A + j (v73/j8_apnirj = v74_A_pnirj; differs only in the queue push flags ipf / ipg). Supporting evidence, NOT results of this folder
- 6bfaa0c3 host6 with MCHK: 23,719 runs, 0 fail, 0 messages, incl. 1,200 input-gap lines; planted errors caught.
- 03c2dc04 port check: PAT0/2/5, 14 images, 3 x 6000 forced scans, nothing fired.
- 2069d01c VCS: 176 lines with all 11 gap types, base and X propagation all pass, random start all pass with the corrected DBG line; pixel write to join read smallest 3 cycles on 31 images (the same 3 measured on A).

OPEN at the seal (the seal releases these jobs, it does not say they passed)
- 2069d01c: layout tests, once a v7.4 layout exists. 142a20fb's request: bt slack with letter 2 (byte3 decoder in a2 -> a3 -> a4 -> end5).
- Known false alarm, DBG only, left as it is: PORTCHK OVERFLOW PSR (top.v) can stop a correct run after a random power-on and a reset of exactly one edge (measured on A + j: 31 of 120 starts; 0 of 240 with 2 or 3 edges). Corrected in 2069d01c's copy only (host1:/var/tmp/v7ver/v74_A_dbg, diff in /var/tmp/v7ver/run/full.v74/COPY.txt): psr_u <= ~rst & (adv3 | jv | st == S_JOIN).
- Synthesis setup: own path groups for i_rst and Xp, v74_A_og, folder host2:/var/tmp/v7/syn/v74_A_og_2.30u0.40i0.35, syn.tcl md5 1b46ed13170e966713076419b4334005, SCE_dc.sdc md5 42664bc6e098389c042f3239b6584e18, input SCE.v md5 a19d0df4168a54d1a642312acd4bf5cc = top + dp + farr + meet + bt of this folder in that order. Netlist md5 46f74f86fe7d855ae1c382b465a3d70a, 1,073,259 um2, worst slack +0.248 (from main).
- Not chosen, kept as files: A + j (1,081,784 um2, +0.03 at the reset into u_bt); A2 = v73/j8_a2pnirj (without the early trace end, -0.307%).
