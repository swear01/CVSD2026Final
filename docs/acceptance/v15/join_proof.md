# Session 7: proofs of the join timing on the final RTL (23 Dec, 16:13)

Property: no join read, and no use of a trace, sees a value that is not written yet. It holds for every reachable window pair, every order of forward and backward row starts, normal pass, replay and forward-only replay.
Tools: yosys + z3 / minisat on the real RTL, base case from reset plus induction. No image is involved in the proofs.
Everything is in `/var/tmp/v7a4/7/fmu` (RTL copies `rtl/`, results `o/`).

## 1. RTL

| | top.v | dp.v | bt.v | meet.v | farr.v |
|---|---|---|---|---|---|
| **U_z** (frozen, /var/tmp/v7/share/v8_U_z) | 69324d36 | 7127b81f | c0ed6c1a | c4f47ccc | 9670d9d6 |
| **U_w** (/var/tmp/v7/share/v8_U_w) | bd88a918 | 8c686baa | b87499d0 | c4f47ccc | 9670d9d6 |

## 2. Proved, on each RTL's own files

| Proof | Statement | U_z | U_w | Script |
|---|---|---|---|---|
| Distance | cycles from the last scan op of a slab to its join read: forward cost own and next slab >= 5, backward cost own >= 3, next >= 2 (3 in the pixel-write proof), pixels >= 3; no op reads a width after its change | PASS | PASS | fmld.sh |
| Array writes | every cost, key and pixel write of the scan is done when the join reads that slab | PASS | PASS | pend.sh |
| Image memory | no waiting or leaving queue word has the address of a join read | PASS | PASS | img.sh |
| Memory use | the join uses only the reads that the proofs above look at | PASS | PASS | use.sh |
| Restart | the trace that S_BT waits for was started in the join just before | PASS | PASS | restart.sh |
| Widths | the only write of a width never meets a running trace (section 4) | PASS | PASS | restart.sh, WID |
| Trace length | a trace takes 20 cycles or more | PASS | PASS | trlen.sh |
| Windows | t and every forward burst slab lie in the forward window; t lies in the backward window; forward pieces have two slabs or more, backward windows are whole zones | PASS | PASS (run on 10/U_g, same bt.v b87499d0) | btwalk5.sh |
| Replay of the path | the scan walks back exactly the recorded trace steps | PASS | PASS | btring3.sh |

Only the forward cost needs distance 5. The others need less, and that is what is proved for them.
Windows on U_z: base 3 cycles (z3), induction depth 2 (minisat); z3 did not finish that induction.
All proofs but Widths, Trace length and Replay of the path also passed on 10/U_m (bac2b2b5) and U_x (26bcc5ba); their bt module is text-identical to U_z's.
Not completed, no claim: U_n (image read), Usr_Um (image read, memory use), U_f.

## 3. The fault that was found and cured
With forward window {0,1,2} and t = 2, forward rows in slab 0 take two bursts, so F can end last in a NORMAL pass. The join then read slab 1's cost at distance 4 of 5. The first cure (W07) only covered replays.
Measured on 10/U before the cure: 17 short reads in 60 directed images; every output was still right.
Cure (session 10's form): S_DRN starts at dc = 15 for this window, so the join is one cycle later.
Windows 03 and 06 need no guard: two slabs never give two bursts, and a forward-only replay never has them. Both are proved, not assumed.
Monitor (`../u/mon.sh`), short reads: U_z 0 on the 60 directed images (63 seams) and 0 on 151 photos (32 seams); U_w 0 on the 60 images.
At 63 seams the 60 directed images reach window {0,1,2} with F last 36 times (counted on U_g); the photos never do in a normal pass.

## 4. The two assumptions main asked about (line numbers: U_z top.v)
**Widths do not change during a trace.** The widths are the registers `w[0..7]`. They are written in two places only: reset (603) and `if (wup & tq[i]) w[i] <= wt1` (608). `wup` (586) needs `st == S_DRN & dc == 1 & shift`. `shift` is set only when S_BT takes the end of a trace (628) and is cleared at the end of S_DRN (620), before the join. A trace starts only in S_JOIN / S_MEET or the first cycle of S_BT (530). So a trace has ended before `shift` rises and none can start before it falls. A replay does not set `shift`, so its drain writes no width.
This is now PROVED (WID), no longer assumed.

**All input is written before row 127 is read in the first pass.** The last word of the image sets `indone` (65) in the same cycle as its queue push `ipush` (82). After that `inv` stays 0 (60), so nothing more is pushed. A row of the first pass starts only with `ccf`, the registered `cfd` (111): `indone | irow > row`, and both write queues and the edge queue empty. `irow` is at most 127, so row 127 can only start with `indone`, that is after the last push and with empty queues.
This is an argument by reading plus simulation, NOT a proof.

**Simulation of both** (`ass.sh`, lines ASM = violation): 2,579 runs each on U_z and U_w (151 photos at 32 seams, 60 directed images at 63, 2,368 corpus runs): 0 violations, all outputs right. Seen per RTL: 286,824 traces, 67,872 width writes, 20,632 reads of row 127.

## 5. Assumptions that remain
| Assumption | Used in | Evidence |
|---|---|---|
| all input written before row 127 is read; no input push after the first pass | image memory | section 4: reading, 0 violations |
| the pixel write queues do not overflow | image memory | 0 violations in the same 2,579 runs; DBG check of session 9 |
| a single seam in the first pass is flagged (`ovf`) before the join | distance | 0 violations in the same runs |
| widths 6..24, at least one slab wider than 6; a trace starts inside its slab | windows, replay of the path | 0 violations in the same runs |
| pointers never lead out of the image, code 3 does not exist; the end of chain 1 (seam 1) is a valid position | windows | by construction of the DP and the walk; no check of its own |
| scan steps are 6 cycles or more apart | replay of the path | proved in restart.sh (STP); the first step after a trace by its STF lemma |
| free-running signals (row spacing, queue room, wall port) may take any value | distance, array writes, image, restart | none needed: this makes the proofs stronger |

Not covered here: the wall queue itself (sessions 2 and 10), wall arithmetic, unknown values and resets (session 4), gate-level timing.

## 6. Planted faults
| Fault | Run on | Result |
|---|---|---|
| guard removed | 10/U_g | caught: distance to the next slab's forward cost (DFN) |
| guard only in replays | 10/U_g | caught (join start time, JST) |
| join one cycle early | 10/U_g | caught (helper statement on the join time) |
| premise "rows and t in the window" removed | 10/U_g | caught (P4) |
| backward half starts first | 10/U_g | caught (helper statements on the turns) |
| queue word may leave in the cycle of a join read | U_x | caught (IP) |
| rewritten row read from the memory | U_x | caught (IT) |
| join reads start one cycle early | U_x | caught (helper statement, not the image property itself) |
| t not joined to the window | 10/U_g and U_z | caught (LEG, PLN) |
| single-slab pieces not closed | 10/U_g | caught (LEG) |
| last burst of a trace not marked | 10/U_g | caught (MRK) |
| width written during the join | U_z | caught (WID) |
| path ring turned by one place too few | U_z | not provable up to depth 8 (the right RTL closes at 4) |
| guard removed, monitor on 60 images | 10/U_ng (session 10) | 18 short reads |
| first-pass row may start during its own input | U_z | caught by the monitor: 105 violations in 3 images |

One first try was no use: dropping only the "queues empty" part of `cfd` gave 0 violations in 3 images, so it does not show anything about that part.
A caught plant means that the proof no longer closes. For the missing guard the images also show that the case really happens.

## 7. Line L (v7.4q + j2), closed by main
RTL `L/rtl_noanc`, 59,381 cycles for PAT2 + PAT5 (measured, -56). Not synthesised. Letters and reasons: TABLE.md, MERGE.md. A margin fitted to PAT2 / PAT5 was withdrawn; evidence in `margins/`.
