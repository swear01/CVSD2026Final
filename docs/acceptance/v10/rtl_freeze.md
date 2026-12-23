# v7.3 RTL freeze: v73/i12, FROZEN 2026-12-23 06:54 (8d10e337, by order of main)
Folder v7/v73/i12 (read-only), copy host1:/var/tmp/v7i71/share/v73_i12. Built by v7/v73/build.sh from pinned parts (v73/parts/md5.txt).
| file | md5 |
|---|---|
| top.v | 984720902397a136ab9e583dbc4408ef |
| dp.v | f738a1ae36393f157c28ac5d57022ecf |
| farr.v | 9670d9d656441ee56574122cc8ca6d7b |
| meet.v | 18c9f3d2343fcaaad567c8f3efe12f43 |
| bt.v | 18a7cfef608b3cabaa34314025e498d2 |

Cycles PAT0-5: 15621, 18856, 29152, 18425, 26273, 30496. PAT2 + PAT5 59,648, photo mean 32,030.1 (149 photos), score 91,678.1 (v7.2: 92,776.6, -1.18%).

| condition for the freeze | by | result |
|---|---|---|
| complete regression, bench tb/ver73 | 2069d01c | PASS 06:49, 0 failures |
| port check: queue model 0 bad (7 of 8 places), PAT0/2/5, 14 images, 3 x 6000 forced scans | 03c2dc04 | PASS 06:26 |
| equivalence RTL against synthesis netlist 3be3f7eb (SRAMs as black boxes) | 13fc90c6 | PASS, 19,522 points; planted case (reset of fa removed) fails at 20 flops |
| no join op reads a cost before it is written | 8d10e337, 03c2dc04, d94a2b09 | PASS, see below |

| test | result | by |
|---|---|---|
| 6 patterns with DBG | 6/6 | 8d10e337 |
| pessimistic X, 20 images (v73/X_SWEEP.md) | 20/20, 0 known->X changes at flops, 0 unknown at SRAM pins and outputs | 8d10e337 |
| fast simulator: photos 151, natural 240, synthetic 152, fuzz 190, wide 80 | 813/813, cycles of i10 on every image | 8d10e337 |
| base + inj on host6, complete repeat | 1,993/1,993, 3 planted errors caught | 6bfaa0c3 |
| fresh fuzz images, fast simulator (outputs, cycles) | 3,000 (2,907 distinct), 0 fail | 6bfaa0c3 |
| unknown inputs at flops of the synthesis netlist, PAT0, SDF 3.5 ns | 297 flops (i9: 953, v7.2: 3,414); 240 of them bt path0 / path1 | 96eac804 |

Join reads (question raised by the v7.4 item "join", which reads one cycle too early; that item is NOT in i12)
- Needed: 5 cycles from the scan op that writes an F cost to the join op that reads it (both at stage 4). Smallest in i12: 6 (lane 0 of the next slab), 7 (own slab).
- F window of zone 0 only with the F half last would give 4, too short. It cannot occur: F starts first and F / G starts alternate strictly; a row of such a window never needs a second burst (that takes three slabs or more); so G is last. A replay of F alone has at least two zones, because a violation at the right wall adds zone 1 and zone 0 cannot raise a left-wall violation (03c2dc04, host1:/var/tmp/v7/rot/hz/ANSWER.md; checked again line by line in the RTL of i12, ak4 and v7.1 by 8d10e337).
- Measured (v73/jstale.py, compares every value a join reads with the register 7 cycles later): i12 2,000 new fuzz images, 1,052,589 reads, 0 old; ak4 and v7.1 190 fuzz images each, 0 old; smallest distance 6 in all three. The check does fire on the faulty j1_g. 03c2dc04: 750 runs per version, d94a2b09: 2,342 runs per version, 0 old.

Limits
- X results are RTL. The netlist needs its own check (96eac804's count, xgate, forced-X script).
- The rule for layouts stays: a layout counts only if every simulation has 0 timing violations.
