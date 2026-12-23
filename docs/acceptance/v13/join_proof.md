# Proof notes for the RTL of v13 (extract of our working notes: only the part about these files)

Steps 1 to 6 below: 1 every backtrace uses a trace started in the join just before it; 2 a trace takes 20 cycles or more; 3 every position of the upper-half trace lies in a marked zone and the stored words are exactly the steps; 4 zone of the shortened slab in both windows; 5 the stored path comes back complete and in order; 6 path steps are at least 6 cycles apart. Tools: yosys with z3 or minisat, induction on the real files.

## v74_A_q = sealed v7.4 + letter q (top a418f83f, dp dd932f27, farr 9670d9d6, meet 18c9f3d2, bt b839903b): CLOSED, 12/23 10:15

All runs on exactly these files. "closes" = base case and induction step pass.

| Proof | Result | Script | Planted error |
|---|---|---|---|
| start order, F-only replay >= 2 zones, forbidden state never reached, distances F own / next >= 5, G own >= 3 | closes | `fmld.py`, `fmld.sh` | join one cycle early, G first, window not widened: caught |
| steps 1 to 6 of the table above | close | `rerun.sh` (all), `restart.sh`, `trlen.sh`, `sat6.sh`, `btring2.sh` | all caught; wrong path rotation: only no longer closes |
| A. which array reads a join depends on (dp.v, x on every other read) | closes | `use.py`, `use.sh` | each of the 6 used reads declared unused: no longer closes |
| B. at each of these reads no write of the scan is outstanding, counted from issue to the real write enable of the array; no pipeline depth assumed | closes | `pend.py`, `pend.sh` | see below |
| C. join reads of the image memory never meet a waiting or moving pixel word | closes | `img.py`, `img.sh` | join reads one cycle early; one zone read although rewritten: both caught |

A + B replace the needed distances that were by reading before (F 5, G 3, key 2, pixels).
Direct test of B (`direct.py`, `d2.sh`; start = any state that satisfies the lemmas): join one more cycle early breaks F next after 7 cycles and G next after 9; F own, G own and key pass (14 cycles), as the distances say; the design without the plant passes 16 cycles. The pixel check of B also stops, because it is stricter than needed (no pixel write of any slot may be outstanding).

G cost of the next slab: 3 is the smallest calculated distance over all windows (`joindist_q.py`; F and G zone 0 only, G last), it was reached in the monitor, and >= 3 is in the induction of `pend.py`. The join does not use this read (`mg0` is masked by `~join4`; proved in A). So the only limit without a spare cycle is F next, 5 of 5.
Monitor `v73/dist.sh` on 8 photos, 32 seams: 5/5 and 3/3; planted one cycle early 4/5 and 2/3.

Still assumed or by hand:
- the proofs are joined by hand (B uses "a used trace ends 13 cycles or more after the last join op", proved in `restart.py`; A uses the join token rules, proved in B);
- pointers never leave the image, code 3 is never stored, the lane from meet is inside its slab, the end of the G chain is a valid position, slab widths 6 to 24 and one slab wider than 6;
- the input is complete and written, and the seam count stable, at the first join (by reading);
- C: the pixel queues do not overflow (checked in simulation), and a word taken from the queue reaches the memory before a later read (by reading);
- layout timing is not covered.
