# v28.11: last design, not submitted

Made after the deadline to see how far the design can go. The submitted version is v27.10 (v16); nothing here replaces it.

The final version of this series: 1.05 % lower AT than v28.10, from fewer cycles, with the same die and the same 1.04 ns clock.

Against v28.10:
- The early backtrace is used more often: it is kept until the join has been checked instead of being dropped and redone, and it now also covers the last seam (`rtl/bt.v`, `rtl/top.v`).
- Rows wait less for the wall SRAM: a start is held back only when a boundary word is really written. The start thresholds in `rtl/wlim.v` were derived again for this. **The new rule must not be used with the old table**, which lets the wall queue overflow.
- Further small control changes that save cycles on most images.
- New synthesis with one more optimization round, and new placement, clock tree and routing.
- A last layout step added 15 buffers and rerouted some wires to reduce crosstalk. Cells already placed and the clock tree did not change.

| Item | Value |
|---|---|
| Declared period (`i_clk`) | 1.04 ns |
| Cycles PAT2 + PAT5 | 69,765 after layout (34,603 + 35,162) |
| Die area | 3,564,560.369 um2 |
| AT, public images | 2.5863e11 (-1.05 % against v28.10, -16.88 % against v16, 3.11156e11; hidden PAT7 not included) |
| Mean cycles, 149 photos / 240 natural images | 35,678.0 / 39,997.1 (RTL; -1.20 % / -1.60 % against v28.10) |

Checks on the layout netlist, with the default SDF of Innovus (written at CYCLE 3.50) and the official testbench (only `PERIOD` and, for extra images, the seam count changed):
- 1.04 ns: PAT0-5 6/6 and seven extreme images 7/7 with correct output, 0 timing violations and 0 SDF errors. No other period was simulated.
- Reset at 1.04 ns: the handshake outputs are 0 at 0.823 and 0.832 ns after the first clock edge of reset.
- Unknown-value start-up with our own testbench: 39/39 correct with 0 violations at 1.04 ns and at 6.0 ns. At 1.04 ns some registers are still unknown at the ninth clock edge in 24 of the 39 runs; the outputs are not affected.
- Formality, layout netlist against the RTL: 19,965 compare points, 0 failures.
- Tool sign-off at CYCLE 3.50: setup +0.094 ns, hold +0.004 ns, removal +0.022 ns, no violation. Innovus DRC, connectivity, antenna and minimum pulse width clean.

Checks on the RTL: 45,528 images and 6,109 runs with delayed starts, 0 wrong outputs. 80 properties of the control logic are proven on an abstract model; this does not prove the pixel output.

Independent audit (a separate AI session, not the course staff): **cleared for release, no broken course rule found.** It ran about 72,600 images on the RTL with 0 wrong outputs. On the layout it repeated PAT2, PAT5, the equivalence check (four deliberately broken versions all fail it), 9 of the 39 unknown-value runs, the timing and the Innovus checks. It also ran 30 resets of two or three cycles during operation: all outputs correct, and no violation after reset is released. 18 of the 30 report violations while reset is active, which the course accepts (A41). The other simulations were read from the original logs.

Open or not done:
- **Timing at 1.04 ns with crosstalk is not closed.** Sign-off is at CYCLE 3.50. With the clocks set to 1.04 ns, no CPPR and crosstalk on, 4 end points fail setup with the default 2 iterations (worst -0.034 ns) and 7 with 10 iterations (worst -0.029 ns). v28.10 has 13 (worst -0.200 ns) and 11 (worst -0.090 ns). With crosstalk off, none fails. The SDF does not contain these extra delays, so the passing simulation does not rule them out. The course asks for no new STA when the simulated period is shorter (#995160), but a real chip might need a longer period.
- There is almost no timing reserve: setup at 1.04 ns without crosstalk is +0.002 ns, and sign-off hold is +0.004 ns (0.000 ns without CPPR).
- **One case of the wall queue is not proven.** In the auditor's exhaustive model, 493 of 494 window pairs never overflow the queue. The pair 7e/c0 can overflow in the model. It did not appear in 54,865 simulated images.
- A reset of only one cycle was not tested on this layout. Earlier versions can fail it; the course does not require it.
- After layout only the images listed above were simulated.
- Three Region/Fence notices come from placement regions that our own scripts set for the clock generator. They are not design-rule errors.
- No ICV DRC or LVS, no GDS, no PrimeTime, power or IR-drop run, and nothing was run on ADFP. This is not a submission package.

`rtl/` holds the seven Verilog files we wrote. The netlist, delay file, layout database, tool reports, libraries and course files are left out on purpose. The RTL needs the cell library and the SRAM model to be simulated or synthesized; neither is here.
