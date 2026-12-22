# v7.2 RTL freeze: v72_ak4, 2026-12-23 05:59 (8d10e337)
Folder v7/scratch_int71/v72_ak4 (read-only)
| file | md5 |
|---|---|
| top.v | 7941f604c8df4164af3b772ffbe80b66 |
| dp.v | b3a48b0ffb960dcf6b5bac10bbc20682 |
| farr.v | a6d0e38fd55793d87540971b59cadbf0 |
| meet.v | 99c5e2fa82662d7a7dae6ce559fe8244 |
| bt.v | f959f8c5303d6cfc4d9980bbe7a4b3a5 |

Cycles PAT0-5: 15628, 18865, 29292, 18577, 26694, 31096. Photo mean 32,388.6 (149 photos). Score 92,776.6.

**A layout counts only if every simulation (6 patterns, 13x3 resets, 39 xgate runs) has 0 timing violations; known cause: 1,577-1,714 unknown lane writes into u_kg in the forward first pass, keys never used.**
Same kind, found later: 384 writes per run into the top byte of the wall SRAMs (WAL[2]) in that pass, the key field of forward wall records. The forward half never uses a key.

| test | result | by |
|---|---|---|
| full regression (ver_new, incl. resets in mid-run, random and unknown start) | 3,998 runs, 0 fail | 2069d01c |
| equality monitor + DBG: 6 patterns, 20 + 14 images, wide 80, synthetic 152, natural 240 at 32 seams, fuzz 190 at 8, 17, 31, 32 seams | 0 fail | 446c15db |
| own sets: 6 patterns, 151 photos, 240, 152, fuzz 190 (also 1, 7, 9, 23 seams), wide 80, 14 pre0 | 0 fail | 8d10e337 |
| forced X at the 32 bt retry flops, SDF, 3.5 ns: netlist after clock-tree optimisation 6eb5dadf, routed netlist 49b14e0e | 12/12 each, 0 violations | 13fc90c6 |
| xgate on the synthesis netlist (39 runs, 24 with forced X) | 39/39 | 8d10e337 |
| control: known-bad v72_bk4 | hangs in both scripts, as it must | 13fc90c6, 8d10e337 |
| poison: all keys of the forward first pass and the initial key array random instead of X, 2 seeds, 6 patterns + 14 images (3 seams) | results and cycles identical | 8d10e337 |

Limits
- The start-up hang (X in bt's retry flops) depends on the netlist. ak4 as mapped in 6eb5dadf / 49b14e0e passes; netlist 2bdd002f (ak4 after optimize_netlist -area) FAILS and must not be used. Every final netlist needs xgate.sh: XGATE PASS 39/39, tb=dc52878f.
- Injected bugs in the new code: 33 of 38 caught, 0 missed, 5 unfinished (2069d01c, rerun 06:06).
- The test at 3.5 ns says nothing about timing at the declared period.
