<!-- Working notes on how the window settings of architecture U were chosen, copied unchanged below this line. -->
# Choice of the forward wall set and margins (session 3). Restarted 2026-12-23 14:43:51
Void: void1/ (split of the 240 nat images by file name). Those images are crops / flips / darkened copies of a few pictures (/var/tmp/v7/P7SET.md), so its halves were not independent. The search was stopped after a few dozen evaluations; no result of it is used.
Split: the one fixed this morning at 04:18, before this idea existed: /var/tmp/v7main/p7/sets.json, tune 75 / valid 74, 149 different photos, no duplicates. screen.l = every third line of tune.l (25), only to rank candidates quickly.
Disclosure:
- Earlier sets were searched with PAT2 / PAT5 in view (../se.py, ../se2.py, ../en.py). They are withdrawn as selections.
- Two of them (A: starts 1,3,4,6 ends 2,3,5, forward margin 10; B: starts 1,3,6 ends 2,3,4,5, predictor) and two sets with 8 packed records were run once on all 149 photos, so I have seen means that contain the valid half. Session 10 ran several forward sets on the 240 images.
- The starting points of the search below are today's walls and random sets from a fixed seed, not A or B.
Limits fixed in advance from the hardware, not from data: G keeps starts 2,4,6 and ends 1,3,5; F has at most 7 records (7 free words beside the edge word); at most one slab with both kinds of record; windows of 2 slabs or more; 3 wall SRAMs, one port, a row starts with at most 2 records waiting.
Rule fixed in advance:
1. The winner on tune is taken; nothing is chosen on valid. valid is run once for the winner, with and without the predictor.
2. The wall set and the predictor are judged SEPARATELY: the wall set must gain on valid against today's walls with the same predictor setting and with today's walls at their own best margins. Otherwise the walls stay as they are.
3. PAT2 / PAT5 are run once, after 1 and 2, for the cycle count only.
14:50:28 Result of the search: final_valid.txt, final_pat.txt. By rule 2 the searched walls are out: on valid -0.76 % (+-0.48) without and -0.42 % (+-0.30) with the predictor, 39:35 and 41:33 photos; not a clear gain.
14:50:28 New candidate U, without any search over borders: forward walls at EVERY slab border (starts 1..6, ends 1..6), backward half as today. Reason: forward records have no key, 12 records of 16 bits + edge word 24 = 216 bits, backward row 6 x 24 + 24 = 168; together 384 = the 3 macros. Margins only as today (8 / 12) or as already chosen on tune (10 / 12; predictor 5 / 8). First tune, then valid once, PAT last.
14:50:46 Candidate fixed after tune: all forward borders, predictor 5/8, skip rule, threshold 2. Now valid once, then PAT.
15:06 RTL measured (p1 = U + predictor, margins F 5 / G 8 as fixed at 14:50 on tune; predictor form (one join split, all gaps) chosen on tune only): see lines appended below. Bugs found by comparing with the model on one photo of the 81-image regression (kodim23), no setting changed.
RTL p1: tune 30,428.9 (-4.73 %), valid 30,138.7 (-4.59 %, 68:6), PAT2+PAT5 57,964 (-2.48 %); base 31,938.1 / 31,589.7 / 59,437.
15:10 RTL p2 tune 30430.9 (-4.72 %) p2 valid 30136.3 (-4.60 %) , PAT2+PAT5 58,032
15:1x wall memory control replaced by a timing form (session 2, registered head per macro): PAT2+PAT5 57,688. Reason was slack, not cycles; margins and predictor unchanged.
15:35 Which halves get the predictor. RTL cycles (10/U with only pf / pg and the margins changed), all outputs right. Margins of a half without predictor: the ones chosen earlier on tune (forward 10, backward 12).
| form | PAT2+PAT5 | tune 75 | valid 74 |
|---|---|---|---|
| none | 58,197 | 31,566.3 | 31,381.4 |
| backward only | 58,289 | 30,984.0 | 30,851.0 |
| forward only | 57,618 | 30,882.7 | 30,580.4 |
| both | 57,691 | 30,292.6 | 30,010.9 |
Area of the whole predictor about 22.0k um2 (session 5, one synthesis) = 423 cycles at 30k = 577.
Decision (main and session 3): both halves, because of the photos. "Forward only" is faster on PAT2 + PAT5 and smaller, but would be picked only because of those two patterns: not taken.
One flag for two lanes: +6.2 % (OR) and +29.7 % (AND) on tune, modelled: out.

## 15:36, main session: predictor frozen
The smaller predictor (3/Ua, also in 10/U_f) is out for today: same cycles, area never measured (synthesis refused a declaration, since fixed). The final RTL keeps the predictor of 10/U_m, settings unchanged (forward 5, backward 8 columns). Fallback without letter m: 10/U_n, same predictor.

## 15:37, exact area form of the predictor (session 5, Usr_Um)
No setting changed; same cycles as U_m. dp part read by hand (register move), function span equal on all 8,388,608 inputs (3/span/s.cpp, planted fault found). Goes to synthesis beside U_m if its full verdict passes by 15:46.

## Frozen RTL: U_z (9/fix/U_z = share/v8_U_z), top 69324d36, dp 7127b81f, bt c0ed6c1a
U_x with one wire renamed (pk -> pkd) and one declaration split. Predictor settings unchanged (forward 5, backward 8 columns), chosen on the 75 photos only.

## 16:14, closed
Final constants: forward margin 5, backward margin 8, predictor on both halves, walls at every border: unchanged since 14:50. U_z: PAT2+PAT5 57,691, tune 30,292.6, valid 30,010.9 (halves measured on 10/U, same mean over the 149 photos).
Limits of this evidence, stated openly:
- valid was planned to be run once. It was run for the winner of the border search, for U in the model, for p1, p2 and for the four predictor forms. No constant was changed after a valid result, but "both halves" was decided at 15:35 with tune, valid and PAT numbers in one table. On tune alone "both" also wins (30,292.6 against 30,882.7), and on PAT it is not the best.
- Means that contain valid had been seen for four earlier sets before this search began.
- The entries from 15:06 on were written by hand after the runs. The scripts and raw results are in this directory; FILES.sha256 fixes their state at closing time, not earlier.
