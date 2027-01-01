# Verification and limits

Release `v28.11`: RTL in `rtl/`, period 1.04 ns, die 3,564,560.369 um², 69,765 cycles for the two public images at 32 seams (34,603 + 35,162). Area x time is 2.5863e11 um²·ns; the submitted version has 3.1116e11. The hidden test image of the course is not included.

Mean cycles of the RTL: 35,678 on 149 photos, 39,997 on 240 natural images. Random noise is the slow case: `make test` shows more than 200,000 cycles for such images.

## What was checked

| Level | Check | Result |
|---|---|---|
| RTL | 45,528 images, and 6,109 runs with random start delays inside the design | all correct |
| RTL | A second, independent check with its own model and about 72,600 images | all correct |
| RTL | 80 properties of the control logic, proven on a model that leaves out the datapath | all proven |
| Layout | Equivalence of the final netlist and the RTL, 19,965 points; four versions broken on purpose | equal; all four found |
| Layout | Simulation with delays at 1.04 ns: 6 public images, 7 extreme images | all correct, no timing violation |
| Layout | Start from unknown register values, 39 runs at 1.04 ns | all correct |
| Layout | Reset of 2 or 3 cycles during operation, 30 runs at 1.04 ns | all correct, no violation after the reset |
| Layout | Static timing at 3.50 ns, the period of the sign-off | setup +0.094 ns, hold +0.004 ns |
| Layout | Design rules, connectivity and antenna in Innovus | clean |

The layout checks used course and library files, so they cannot be repeated from this repository. `make test` repeats the functional check of the RTL on a small scale.

The second check was made by a separate AI session that had not worked on the design. It is not a judgement of the course staff.

## Limits

- **1.04 ns is a simulated period, not a signed-off one.** With the clocks set to 1.04 ns and crosstalk on, static timing finds 4 paths that are too slow, the worst by 0.034 ns (default 2 iterations, without CPPR; with 10 iterations 7 paths, 0.029 ns). With crosstalk off there are none. The delays used in the simulation were written at 3.50 ns and do not contain this effect. A real chip may need a longer period.
- **Almost no reserve:** 0.002 ns setup at 1.04 ns without crosstalk.
- **One case of a queue is not proven.** The queue of border records holds 12 entries. An exhaustive model of 494 pairs of windows shows that 493 never overflow it. For one pair (`7e` and `c0`) the model has a path to an overflow. 54,865 simulated images never took it.
- A reset of a single cycle was not tested on this layout. Earlier versions can fail it.
- No ICV design-rule check or LVS, no power or supply-drop analysis and no GDS were made for this version.
