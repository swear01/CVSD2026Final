# v7/tb/ver: regression of the SCE RTL
One command: `v7/tb/ver/regress.sh quick` (about 450 runs) or `full` (about 1500 runs + 100 fresh fuzz images). It copies `v7/rtl` (or `RTL="files"`), builds all variants in parallel, exits 0 only if every run passed. `J=` jobs (6 on host1), `SEED=` repeats a run, scratch in /var/tmp/v7ver.

| file | purpose |
|---|---|
| tb_ver.sv | bench: list of runs in one process; input gaps, reset length, aborted runs, changing seam number, garbage after the last word; protocol and X checks on ports and macro pins |
| reset.sh | `reset.sh RTLDIR v71|v72b`: 2,704 (v71: 1,818) pairs of a run cut off by a reset and a complete run; MODE=base, rnd, xprop |
| directed/ | 17 images in which an exact cost tie at a window wall is the only reason of a replay (from the C++ model with the tie rule removed); in every quick and full run |
| craft2.py | 84 strip images in $SCRATCH/strip: slabs reach the minimum width 6 |
| $SCRATCH/narrow | 10 images (copy of scratch_edge/inj/img_w7, generator inj/craft_w7.py) for a write beside the read of a narrow slab; also copied into $SCRATCH/targets, so every quick and full run has them |
| $SCRATCH/cyc.sh RTLDIR | cycles of the photos and narrow images against v7.3 i12 (ref/cycles_i12.txt); fails at mean +0.5 % or one image +6 %. The only check that sees a legal but wrong slab choice (planted single_reach: mean +6.8 %) |
| $SCRATCH/photo | 149 real photos, copy of the list in /var/tmp/v7/P7SET.md; full: all, quick: 12 |
| ver_dpi.cpp | golden from the project PDF; lockstep compare of all 32 macros and of the frontier with `v7/model/arch.cpp` after every pass |
| chk_int.vh | queue / wall FIFO overflow, reservations, read before queued write, row spacing. A check switches itself off (with a NOTE) when its signals are renamed |
| selftest.sh | golden against the official .dat files (images and seam columns) and tools/model/sce.py |
| craft.py, corpus.sh, corpus.cpp | hand-made images; smallest image set that covers every plan event (windows, t, replay F/G/both, shift only, width 6-8, walls, edges) 3 times |
| cov.sh | line / condition / branch coverage |
| mutate.sh | seeded bugs: does the bench see them? |
| gate.sh NETLIST [SDF PERIOD] | the same bench on a netlist, all FFs unknown at start |
| xfirst.py, vcdval.py, wavetab.py | first X / values / cycle table from `+VCD=f +V0=cycle +V1=cycle` |

Variants: base, rnd (random initial state = real chip), xprop (pessimistic X = predicts gate-level hangs), inj (+INJ: false late violations, `idle` held low: replay from the meet state, replay that waits), latch (FARR_LATCH, only if the RTL has it), official (00_TB/testbench.sv), rst (one-edge resets at chosen offsets in every state of the top FSM, each followed by a complete run), porx / porr (first run after power-on with 1, 2, 3 reset edges, one process per run, unknown / random registers).
xprop builds use a copy of the RTL with `function automatic`: VCS leaves out every block that calls a static function (NOTE at build time if one is left out).
One image: put `image seams gap reset_cycles input_delay_ps seed abort_cycle` (all codes: head of tb_ver.sv; abort -NOOOS = OOO cycles after the N-th entry into state S) in a file and run `$(./build.sh base)/simv -no_save +LIST=file`.

Never run corpus.sh while a regression is running: it replaces the images the runs read.
