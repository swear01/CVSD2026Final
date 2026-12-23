# Session 8: attack on the frozen RTL U_z (top 69324d36, dp 7127b81f, bt c0ed6c1a, meet c4f47ccc, farr 9670d9d6), 2026-12-23 16:15
All runs: Verilator, every check on (atk/inst.py: seams, output, state against a cold scan after every pass, queues, edge words, join distances, RTL's own DBG monitors). Text identical to share/v8_U_z.

| set | images | seams | broken |
|---|---|---|---|
| 13-bit limit (l_sat.1 to .6) | 2,100 | 32, 40, 48, 56, 63, 63 | 0 |
| 60 directed join images of session 7 | 60 | 32 and 63 | 0 |
| short-read images (17 of U, 9 of p1) | 26 | 48 and 63 | 0 |
| base list / exact 64-column diagonals / edges and narrow slabs | 76 / 219 / 300 | 32 / 33 / 48 | 0 |
| guided fuzz, seeds 9000 to 9005, 330 s x 6 | 5,100 (5,769 runs) | 1 to 63 | 0 |

- 13 bits: 1,514 of the 2,100 images really read a saturated wall record (2,400,508 reads). Each one must give a violation (assertion): never failed. (A list's last image is not in the image count.)
- Planted in U_z, output alone, image img/sat/k1_2.raw, 32 seams (222 saturated reads, 94,592 cycles): record cut to 13 bits, saturation without violation, record cut to 12 bits: all three give a wrong seam 13.
- Join: smallest distance F own 6, F next slab 5 (5 needed), G own 4 (3), G key 4 (2). No short read.
- Image write to join read: smallest seen 5 (on U_x), 8 on the U_z lists; no write after the join has read the word.
- Wall queue: at most 7 of 8, input phase at most 3. No overflow.

## Wall queue at 8 of 8: NOT reached in RTL
Session 10's model reaches 8 in one of 507 window pairs only: F = 7e, G = c0. Stress copies (never for synthesis):
| copy | what | result |
|---|---|---|
| U_zs | random extra delay of row starts | 17 images, 0 broken, at most 6 |
| U_z8b, U_z8sb | windows widened to 7e / c0 where legal, without / with delays | 540 images each, 24 seams, 0 broken, at most 7; the pair came up in 14 passes |
| U_zq2, U_zq3 | this pair forced in every pass, delays, with / without extra edge words; only queue and edge word checks count, the seams are wrong by intention | 56 short runs each (219 forced passes each) and 488 longer runs: no overflow, at most 7 |
So the last place rests on the exhaustive model, not on a run.
The overflow assertion does work: U_zq injected edge words behind the point where the start rule sees them (not possible in the real design) and overflowed in 75 runs.
First forced copies (U_z8, U_z8s) showed row distance 4: a fault of my forcing (first slab taken from the unforced window), not of U_z.

Not covered: X behaviour, timing, SRAM model limits; tests are samples, no proof.
