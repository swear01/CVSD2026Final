# v7 architecture spec (2026-12-22 23:00)

Functional truth: `v7/model/arch.cpp` (all arrays there are the physical ones). Run: `g++ -O2 -std=c++17 arch.cpp -o /var/tmp/v7/bin/arch; arch -m 12 IMG.raw`.
Verified: 394 images x 32 seams equal to the golden model. PAT2 + PAT5 = 61.5k cycles in the model (about 60.5k with F computed during input).
Technology: 0.13 um, slow corner, target 1.6 ns after APR (about 18 FO4). FFs are expensive (DFFQX1 [lib value], TLATX1 [lib value], NAND2 about [lib value] um2): keep pipeline registers few.

## Idea
Rows 0..63 forward DP `F` (M = cost from the top). Rows 127..64 backward DP `G` (cost to the bottom, includes CU of its own row).
Arithmetic is the same for both: cand U = M'[j], L = M'[j-1]+|U-L|, R = M'[j+1]+|U-R|, new M = min + |L-R|, where U is the pixel of the previously processed row.
Ties: F uses U, L, R. G uses keys: each gap between neighbouring columns has K = {merge row, win} (7 bits: row-65 in 6 bits, win=1: right one is better).
Between columns a<b the order is the key with the largest row in the gaps a..b-1, the right-most gap on equal rows.
Join: min over row-64 column k of F-step(k) without CU + G64[k]; ties by the G64 keys.
Every pass recomputes only a window of zones (zone = 2 slabs = 48 columns). Values outside are proven unchanged by a check on the wall columns.

## Layout
8 slabs x 24 lanes; slab s holds w[s] pixels, left packed (lanes 0..w-1). Same layout in all rows. Start: 24,...,24,20. Each seam shrinks one slab t.
Image: 24 macros, address {row,slab}; bank = lane for rows 0..63, 23-lane for rows 64..127 (so F and G write-backs often fit in one cycle).
Pointers: 5 macros, address {row,slab}; lanes in groups g of 5 (0-4, 5-9, 10-14, 15-19, 20-23), macro = (g + row) mod 5.
Walls: 3 macros as one 24-bit word, address {row, idx}: idx 0 = edge pixels {last-1, last, first}; idx 1..3 = left wall (lane 1) of slab 2,4,6; idx 4..6 = right wall (lane w-2) of slab 1,3,5.
Wall word = {key[6:0], pair code[2:0], M[13:0]}. Pair = pointers of lanes (0,1) or (w-2,w-1).

## Codes
Direction, 2 bits: 0 = U (same column), 1 = L (column-1), 2 = R (column+1). F: column of the predecessor in row i-1. G: column of the child in row i+1.
Pair code of (a,b), a the left lane: 3a+b, and (R,R) = 7. (R,L) never occurs.
Pointer byte of group g: {dir(lane 5g+4) [7:6], pair(5g+2,5g+3) [5:3], pair(5g,5g+1) [2:0]}; group 4 has no fifth lane (0). Lanes >= w are written as U.
Position: {slab[2:0], lane[4:0]}.

## Modules (Verilog-2001 style, flat ports, `i_clk`, synchronous active-high `rst` only on control state; no reset on data registers)

### meet.v (join tournament)
    module meet(input clk, input v, input [2:0] s, input [4:0] w, input [335:0] f, input [335:0] g, input [47:0] d, input [167:0] k,
                output done, output [2:0] ks, output [4:0] kl, output [1:0] kd);
v is high for 8 consecutive cycles, s = 0..7. Lane l: f[14*l +: 14] = F-step value, g[14*l +: 14] = G64, d[2*l +: 2] = direction of the F step,
k[7*l +: 7] = {row6, win} key of the gap to the right of lane l (for lane w-1: gap to lane 0 of slab s+1; in the last slab it is irrelevant). Lanes >= w invalid.
Result: column with the smallest f+g (15 bits), ties by the order rule. `done` pulses for one cycle with ks/kl/kd valid and they stay valid until the next `v`. Latency after the last v: at most 6 cycles, fewer is better.

### bt.v (backtrace, seam memory, window plan)
    module bt(input clk, input rst, input start, input [2:0] ks, input [4:0] kl, input [1:0] kd, input [39:0] w,
              output [4:0] pcen, output [49:0] pa, input [39:0] pq,
              output done, output [2:0] t, output [3:0] zf, output [3:0] zg, output so,
              input fstep, output [7:0] fpos, input gstep, output [7:0] gpos);
- w[5*s +: 5] = width of slab s; stable from `start` until all steps are taken.
- pcen (active low) / pa[10*b +: 10] are registered outputs that drive the pointer macros; pq is the raw macro output and must go straight into a register (1.5 ns access): address register at edge 0, macro samples at edge 1, pq captured at edge 2.
- Start: row 64 column = (ks,kl); row 63 column = that column moved by kd. F chain: rows 63 down to 0 using the pointers of rows 63..1. G chain: rows 64 up to 127 using pointers of rows 64..126.
- Both chains share the port, one address row group per cycle: up to 4 (or 5) consecutive rows of the same (slab, group) per access. Speculate that a chain stays in its group; a miss restarts that chain. Model: mean about 48 cycles per pass; below 60 is fine. Latency per miss matters less than area.
- Directions are stored (2 bits x 128 rows, or less) and replayed: after `done`, fpos = seam position {slab,lane} of row 0 and each `fstep` advances it to row 1, 2, ...; gpos starts at row 127 and each `gstep` moves to 126, 125, ... New value valid the cycle after the step pulse. Steps come at least 5 cycles apart per half.
- Plan (function `pass()` in arch.cpp with TPOL=1, MARG=12, MINW=6, HL=12, QD=2): t = slab that shrinks, zf / zg = zone masks of the F and G windows, so = "shift only" fallback. Valid with `done` (it may take a few cycles after the last row).

### dp.v, fetch, top: main session.

## Verification
`arch -v` prints the plan of every pass. The RTL prints the same trace under `+define+DBG`. Unit benches compare with vectors dumped from arch.cpp.
