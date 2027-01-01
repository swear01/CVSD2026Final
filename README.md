# Seam Carving Engine

[![test](https://github.com/swear01/CVSD2026Final/actions/workflows/test.yml/badge.svg)](https://github.com/swear01/CVSD2026Final/actions/workflows/test.yml)

A chip design that makes a picture narrower by removing the seams that matter least. It takes a 188 x 128 gray image, removes 8 to 32 vertical seams one after the other, and sends out the result. The output equals, bit for bit, a full recomputation of the forward energy after every seam.

Final project of team055 ([swear01](https://github.com/swear01), [No-one-Here1111](https://github.com/No-one-Here1111)) for the NTU course Computer-Aided VLSI System Design, fall 2026. The goal was the lowest product of die area and run time.

**[Watch the 9-minute talk](https://swear01.github.io/CVSD2026Final/)**, which shows the real algorithm at work, or read the [slides](docs/slides/slides.pdf).

<img src="docs/layout.webp" width="360" alt="Cell placement: 32 SRAMs in a ring around the logic">

*Cell placement of the final version: 32 SRAMs in a ring, the logic in the middle and between them.*

## Results

| | Submitted version | Final version (this code) |
|---|---|---|
| Clock period | 1.54 ns | 1.04 ns |
| Cycles, two public images | 57,691 | 69,765 |
| Die area | 3.502 mm² | 3.565 mm² |
| **Area x time** | 3.112e11 | **2.586e11** um²·ns (-16.9 %) |

TSMC 0.13 um, 32 SRAMs of 1024 x 8 bits. Cycles count the input clock. In the final version the core runs on a slower clock made on the chip, so compare the time, not the cycles. The final version was finished after the deadline and was not graded.

## Quick start

Needs [Verilator](https://verilator.org) 5, a C++17 compiler, make and Python 3.

```bash
make test                          # 64 self-made images against a C++ model, one also against Python
make run IMG=photo.pgm SEAMS=32    # your own 188 x 128 binary PGM; the result is build/out.pgm
```

The test bench, the test images and the behavioral models of the SRAM and the clock cells are our own, so nothing from the course or the foundry is needed. This is a zero-delay simulation: it checks the function and the cycle count, not the timing.

## How it works

- **Recompute only what changed.** Removing a seam changes the path costs only near it. Each pass recomputes a small window and compares its border with the stored old values. If they are equal, everything outside is still valid; if not, the window grows and runs again.
- **Meet in the middle.** One half of the costs runs from the top down, the other from the bottom up. They share one datapath of 24 pixels per cycle, and both halves of the path are traced back at the same time.
- **Start early.** The traceback starts on a predicted end point while the costs are still being computed, and is redone only if the guess was wrong.
- **Two clocks.** Input and output take a fixed 22,016 cycles, so they run on the fast input clock. The core and the SRAMs run on a clock with 1.5 times the period.

More in [docs/architecture.md](docs/architecture.md).

## Directory

| Path | Contents |
|---|---|
| `rtl/` | The design in Verilog. Top module `SCE` in `top.v` |
| `sim/` | Verilator test bench, models of the SRAM and of the cells that the RTL names |
| `model/` | Reference model in Python |
| `docs/` | [Architecture](docs/architecture.md), [verification and limits](docs/verification.md), [design notes in Chinese](docs/design/README.md), talk and slides |

## Limits

- 1.04 ns is the period at which the post-layout simulation passes. Static timing was signed off at 3.50 ns. At 1.04 ns with crosstalk, 4 paths are still too slow, by at most 0.034 ns.
- This is not a tape-out package: no foundry DRC or LVS was run on the final version.
- Synthesis and layout need the cell and SRAM libraries, which we may not share. Netlists, layout files and those scripts are not here either.

Details are in [docs/verification.md](docs/verification.md). Much of the design work was done by AI agents; the talk tells how.

The history of this repository goes back to November 2026 and holds all earlier versions; see [docs/history.md](docs/history.md).
