# v7.4 + letter q: v74_A_q = v73/j7q_njpnir. NOT SEALED. Written 2026-12-23 10:1x (8d10e337, by order of main)

**proof: closed** 2026-12-23 10:17 (03c2dc04, all steps and controls on exactly these files; condition for package and submission). G next: calculated minimum 3, needed 3, and the join does not use that read. The needed distances are now proved, not by reading. Still assumed or by hand: the proofs are joined by hand; pointers inside the image, valid end of the G chain, slab widths 6 to 24; input complete and seam count stable at the first join (by reading); pixel queues do not overflow (simulation only); layout timing not covered. Full list: v7/scratch_rot/JOIN_PROOF.md. Layouts are allowed by main at our own risk.

Folder v7/v73/j7q_njpnir (read-only), copy host1:/var/tmp/v7/share/v74_A_q (same md5s). = sealed v7.4 (FREEZE_v74.md) with one change, in top.v only.
| file | md5 |
|---|---|
| top.v | a418f83ff0a8c5b04abc840c0f953300 |
| dp.v | dd932f27e61813d2f898a5291907f9a1 (= v7.4) |
| farr.v | 9670d9d656441ee56574122cc8ca6d7b (= v7.4) |
| meet.v | 18c9f3d2343fcaaad567c8f3efe12f43 (= v7.4) |
| bt.v | b839903b8d8bc7ec911678741001c768 (= v7.4) |
| joined SCE.v (top, dp, farr, meet, bt) | 66eb243004f81c88aa6f4497dfa608ce |

Content: v7.4 + letter q: the join starts one cycle earlier (jgo dc 1 -> 0, wup dc 2 -> 1, dend dc 4 -> 3; the DBG dump dc 5 -> 4).
Cycles PAT0-5: 15605, 18756, 29005, 18403, 26223, 30432. Photo mean 31,765.1 (149), score 91,202.1 (v7.4: 91,300.4, -0.108%).

## Package inputs (for 1f30da43)
| item | value |
|---|---|
| RTL | v73/j7q_njpnir/{top,dp,farr,meet,bt}.v, or joined /var/tmp/v7i71/qsyn/g_A_q_399/01_RTL/SCE.v |
| synthesis netlist | /var/tmp/v7/host6_in/g_A_q_399/SCE_syn.v 8a153ed4b3ba561d2a2eb0b0ce70bbb7 |
| SDC | same folder, 40dbffab85acf983aa496fadafd3aec5 (= v7.4's except the date line) |
| SDF | bea988d26c4d0de7412fbe7e1065b429 |
| ddc | f017558619d21c1a130e6aea7bce880c |
| svf | 406fa75cc5b637375fc30f2925ceda5b |
| synthesis scripts | /var/tmp/v7i71/qsyn/g_A_q_399/02_SYN: syn.tcl af86ebc547594b2ae8146758026826ba (v7.4's with uncertainty 0.399), SCE_dc.sdc 42664bc6e098389c042f3239b6584e18; reports in Report/ |
| cycles for time | PAT2 29,005, PAT5 30,432 |
| std cells / dp / worst i_rst / register-to-register slack at 2.30 | 1,076,226 / 783,620 um2 / +0.250 / +0.299 |
| layout netlist, SDF, DEF, GDS, area, period | none yet |

Reserve: g_A_q, uncertainty 0.400, netlist 8a4c366abd32ce77e8a73108232ba4b7, 1,072,422 / 780,407 um2, +0.214 / +0.300. State of its checks: equivalence PASS 19,518 points; gate patterns 6/6 with maximum delays, 0 violations; X start-up PASS 39/39 (10:14). Its QN pins of 2 EDFFTRXL flops (fa) are open. Files: /var/tmp/v7i71/qsyn/g_A_q/02_SYN.

## Tests of the RTL, all on these files
| test | result | by |
|---|---|---|
| review of the change; 6 patterns with DBG and distance monitor | clean; 6/6 | 8d10e337 |
| photos 151; fuzz 190; 472 images; pessimistic X | 0 fail; X 6/6 with 0 known->X edges; replay from meet 20/20 | 8d10e337 |
| 8,000 fuzz runs at 32, 31, 17, 8 seams, every join read measured | 0 too short | 8d10e337 |
| full host6 set, monitor in every run (gaps 1,200, regression 1,730, inj 3 x 263, fuzz 20,000, 20 directed); second set with two monitors | PASS, 0 too short; planted errors fire at distance 4 in Xcelium. 364 of 20,000 fuzz images are slower than v7.4 (worst 59 cycles), all with a replay from the meet; fuzz mean -0.09%. /var/tmp/v7bal/res/V74_A_Q_RECORD.txt | 6bfaa0c3 |
| full regression in VCS: base 1,743, xprop 295, rnd 588, injected violations 276, gaps 176 x 2, fuzz 30,006, reset pairs 3 x 2,704, one-edge reset 738, power-on X 120, random 600 | PASS, 0 too short. With the old injection rule (violations at walls that do not exist) 26 of 276 stop with F own 4 of 5; corrected rule 0; this rests on the proof (closed, see the top line). /var/tmp/v7ver/run/full.v74_q/RECORD.txt | 2069d01c |

Smallest distance / needed: F own 6/5, **F next 5/5**, G own 4/3, **G next 3/3**, G key 4/2, pixels own G 4/3, own F 6/2, next 3/2, image SRAM 2/1. Exactly one less than v7.4. The two bold ones have no spare cycle; both were reached in tests.

## Tests of netlist 8a153ed4
| test | result |
|---|---|
| gate patterns, SDF, 3.5 ns, typical and maximum delays (the latter with negative timing checks) | 6/6 both, 0 violations, cycles as RTL; timing checks 99.99% annotated |
| equivalence against these files | PASS, 19,518 points; planted error fails at 20 points |
| X start-up (xgate) | PASS 39/39, 0 violations |
| rstx.py | clean |

## OPEN
- proof: closed, see the top line and v7/scratch_rot/JOIN_PROOF.md.
- Accepted by main for package and submission (12/23 10:17), with these assumptions, the same as for v7.3 / v7.4:
  - the separate proofs are joined by hand;
  - pointers never leave the image, code 3 is never stored, the lane from meet is inside its slab, the end of the G chain is a valid position, slab widths are 6 to 24 and one slab is wider than 6;
  - the input is complete and written, and the seam count stable, at the first join (by reading);
  - the pixel queues do not overflow (checked in simulation), and a word taken from the queue is written before a later read (by reading);
  - layout timing is not covered.
- The needed distances (F 5, G 3, key 2, pixels) are proved on these files, no longer by reading. F next, 5 of 5, is the only limit without a spare cycle; the join does not use G next.
- Each layout netlist needs its own gate patterns, equivalence and X start-up run. LVS: 3 MDFFHQ flops that v7.4 lacks (ran_reg_0_, st_reg_1_, wfr_reg_2_); qnopen.py does not list the type.
- ADFP synthesis check (part A, check only, submits nothing): 779b7e91 runs it on VM-2 after v11, about 10:20, 21-24 min; kit /var/tmp/v7pack74/v74A_v74_A_q.tar.gz (1f30da43, sha256 7b15f538...) built; start only after his "home synthesis SAME" (packed SCE.v must give 8a153ed4), expected 10:20-10:30. If the packed SCE.v gives another netlist than 8a153ed4, this page changes.
- Known DBG-only false alarm PSR: as in v7.4.
- Fallback: sealed v7.4 (tag v7.4-rtl-seal, netlist 46f74f86).
