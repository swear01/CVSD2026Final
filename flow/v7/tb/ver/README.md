# v7/tb/ver: regression of the SCE RTL
One command: `v7/tb/ver/regress.sh quick` (about 450 runs) or `full` (about 1500 runs + 100 fresh fuzz images). It copies `v7/rtl` (or `RTL="files"`), builds all variants in parallel, exits 0 only if every run passed. `J=` jobs (6 on host1), `SEED=` repeats a run, scratch in /var/tmp/v7ver.

| file | purpose |
|---|---|
| tb_ver.sv | bench: list of runs in one process; input gaps, reset length, aborted runs, changing seam number, garbage after the last word; protocol and X checks on ports and macro pins |
| ver_dpi.cpp | golden from the project PDF; lockstep compare of all 32 macros and of the frontier with `v7/model/arch.cpp` after every pass |
| chk_int.vh | queue / wall FIFO overflow, reservations, read before queued write, row spacing. A check switches itself off (with a NOTE) when its signals are renamed |
| selftest.sh | golden against the official .dat files (images and seam columns) and tools/model/sce.py |
| craft.py, corpus.sh, corpus.cpp | hand-made images; smallest image set that covers every plan event (windows, t, replay F/G/both, shift only, width 6-8, walls, edges) 3 times |
| cov.sh | line / condition / branch coverage |
| mutate.sh | seeded bugs: does the bench see them? |
| gate.sh NETLIST [SDF PERIOD] | the same bench on a netlist, all FFs unknown at start |
| xfirst.py, vcdval.py, wavetab.py | first X / values / cycle table from `+VCD=f +V0=cycle +V1=cycle` |

Variants: base, rnd (random initial state = real chip), xprop (pessimistic X = predicts gate-level hangs), latch (FARR_LATCH), official (00_TB/testbench.sv).
One image: put `image seams gap reset_cycles input_delay_ps seed abort_cycle` in a file and run `$(./build.sh base)/simv -no_save +LIST=file`.
