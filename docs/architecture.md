# Architecture

## One seam

```mermaid
flowchart LR
  IN[32-bit input] --> IMG[(24 image SRAMs)]
  IMG --> FILL[close the gap of the last seam]
  FILL --> DP[24-lane datapath, top and bottom half in turn]
  DP <--> WALL[(3 border SRAMs)]
  DP --> DIR[(5 direction SRAMs)]
  DP --> MEET[join in the middle]
  MEET --> BT[traceback in both directions]
  DIR --> BT
  BT --> PLAN[plan the next windows]
  PLAN --> FILL
  IMG --> OUT[32-bit output]
```

1. **Scan.** Both halves of the image recompute the path costs inside a window. While a row is read, the gap that the last seam left is closed.
2. **Border check.** The new values at the edge of the window are compared with the stored ones. Equal: everything outside is still valid. Different: only that half runs again with a wider window.
3. **Join.** At row 64 the costs of the two halves are added, and the smallest sum gives the seam.
4. **Traceback.** Both halves follow the stored directions at the same time, five rows per read.
5. **Plan.** The new seam decides the next windows.

The first pass is special: it runs from top to bottom over the whole image while the image is still coming in.

## Files

| File | Contents |
|---|---|
| `top.v` | Control, SRAM access, write-back and border queues, input and output |
| `dp.v` | Datapath of 24 lanes, border comparison |
| `farr.v` | Costs of the previous row |
| `meet.v` | Join of the two halves: a tournament over the columns |
| `bt.v` | Traceback, merge predictor, window plan |
| `wlim.v` | Start limits that keep the border queue from overflowing |
| `ckgen.v` | Core clock from the input clock |

The RTL names three kinds of parts from the library directly: the SRAM `sram_1024x8_t13` and the gates that force the outputs to 0 in reset (`top.v`), and the cells of the clock generator (`ckgen.v`). `sim/models.v` has behavioral models of all of them.

## Details that matter

- **Memory.** A row of the image is 8 slabs of 24 pixels. One read gives one slab, one pixel from each image SRAM. The order of the pixels changes from row to row, so that writes of one half rarely block the other.
- **Ties.** The reference breaks ties from the top down, but the lower half is computed from the bottom up. Each pair of neighbouring columns there keeps a 7-bit key: the row in which their best paths meet, and which one wins. That is enough to decide every tie as the reference does.
- **11-bit costs.** Costs stop at 2047. If a saturated value could matter, the pass is repeated with exact costs.
- **Prediction never changes the result.** Predicted windows and traceback starts only save cycles. A wrong guess is found by a check and repeated.
- **Clock.** The core clock rises every 1.5 periods of `i_clk`. Signals cross between the two only at edges that fall together, so no synchronizers are needed.

## Interface

| Signal | |
|---|---|
| `i_clk`, `i_rst` | Clock, and reset, active high. Hold reset for at least two clock edges. The SRAM enables turn off at once, everything else at the clock edge |
| `i_seam_num[7:0]` | Number of seams, 8 to 32 |
| `i_in_data[31:0]`, `i_in_valid`, `o_in_ready` | Input, 4 pixels per word, leftmost pixel in the top byte. A word is taken when both valid and ready are 1 |
| `o_out_data[31:0]`, `o_out_valid` | Output in the same format, without back-pressure |

The engine handles one image per reset.
