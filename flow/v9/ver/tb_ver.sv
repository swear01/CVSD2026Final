// Regression bench for SCE (see README.md). One process runs every line of +LIST in sequence, reset between the lines, nothing else cleared.
// line:  image(.raw|.dat) seams gap rstcycles idly_ps seed abort
//   gap: 0 none | 1 p=1/8 | 2 p=1/2 | 3 p=7/8 | 4 long gaps at the start of a slab word group | 5 long gap every 47 words | 6 single gap, position moves with the seed
//        7 gaps only in the last two rows | 8, 10 random gaps in rows 64.. (p=1/2, 15/16) | 9 long stall once per row in rows 64.. | +16 valid raised already during reset | +32 input stays valid with garbage after the last word | +64 i_seam_num changes after the last word | +128 valid raised together with the release of the reset
//   rstcycles 1: the shortest legal reset, one clock edge
//   abort > 0: give up after that many cycles (next line must still pass) | -NOOOS: OOO cycles after the N-th entry into FSM state S
// Output:  RUN <image> <args> PASS|FAIL cyc= out= err= state= x= int=
`timescale 1ns/1ps
import "DPI-C" function int v_open(string fn, int seams);
import "DPI-C" function int unsigned v_in(int i);
import "DPI-C" function int unsigned v_gold(int i);
import "DPI-C" function void v_put(int m, input logic [8191:0] x);
import "DPI-C" function void v_front(int s, int q, int wd, input logic [335:0] x);
import "DPI-C" function int v_check(input int t);
import "DPI-C" function int v_tdiff();
import "DPI-C" function int v_path(input int i);
`ifdef GATE
 `define IMGI(g) \IMG[g].u_img
`endif
module testbench;
  reg clk = 1, rst = 0, in_valid = 0; reg [7:0] seam = 8'hx; reg [31:0] in_data = 'x;
  wire in_ready, out_valid; wire [31:0] out_data;
  real period = 10.0; realtime idly;
  integer maxc = 250000;
  initial begin void'($value$plusargs("PERIOD=%f", period)); forever #(period / 2.0) clk = ~clk; end
  SCE u_SCE (.i_clk(clk), .i_rst(rst), .i_seam_num(seam), .i_in_data(in_data), .i_in_valid(in_valid), .o_in_ready(in_ready), .o_out_valid(out_valid), .o_out_data(out_data));
`ifdef SDFF
  initial $sdf_annotate(`SDFF, u_SCE);
`endif

  // ------------------------------------------------------------ run control
  reg ahit = 0, rnow = 0; integer aent = 0, aoff = 0;
  string list, img, res; integer fl, rc, n, seams, gap, rstc, idp, sd, abrt;
  integer nin, nout, tot, err, cyc, xerr, stbad, pass, i, runs = 0, fails = 0; integer interr = 0;
  reg armed = 0, live = 0, model;                                    // armed: reset seen twice; live: a run is going on
  integer rs, xread = 0; bit fin; reg [31:0] said = 0;
  function automatic bit hole(input integer k); // drop valid before word k?
    integer r; r = $urandom(rs); rs = rs + 1;
    case (gap & 15)
      0: hole = 0; 1: hole = (r[2:0] == 0); 2: hole = r[0]; 3: hole = (r[2:0] != 0);
      4: hole = ((k % 47) % 6 == 0) & (r[4:0] != 0); 5: hole = (k % 47 == 46) & (r[5:0] != 0); 6: hole = (k == sd % 6016) & (r[3:0] != 0);
      7: hole = (k > 5922) & (r[1:0] != 0); 8: hole = (k > 3007) & r[0]; 9: hole = (k > 3007) & (k % 47 == sd % 47) & (r[8:0] != 0); 10: hole = (k > 3007) & (r[3:0] != 0); default: hole = 0; endcase
  endfunction
  task drive;
    integer k; bit took;
    k = 0; if (!(gap & 144)) #(idly);   // released together with the reset: this is already the input delay after an edge
    while (k < 6016) begin
      if (hole(k)) begin in_valid = 0; in_data = 'x; @(posedge clk); #(idly); end
      else begin in_valid = 1; in_data = v_in(k); took = 0;
        while (!took) begin @(posedge clk); took = (in_ready === 1'b1); #(idly); end
        k = k + 1; nin = k; end
    end
    if (gap & 32) begin in_valid = 1; repeat (3000) begin in_data = $urandom; @(posedge clk); #(idly); end end
    in_valid = 0; in_data = 'x;
    if (gap & 64) seam = ~seam;
  endtask
  task one;
    err = 0; xerr = 0; stbad = 0; nin = 0; nout = 0; cyc = 0; pass = 0; interr = 0; tot = (188 - seams) * 32; rs = sd; fin = 0; xread = 0; said = 0; armed = 0;
    if (!v_open(img, seams)) begin $display("RUN %s cannot open: FAIL", img); fails = fails + 1; end
    else begin
      idly = idp / 1000.0;
      if (!rnow) @(posedge clk); if (!rnow) #(idly); rnow = 0; live = 0; rst = 1; in_valid = 0; in_data = 'x; seam = seams;
      if (gap & 16) begin in_valid = 1; in_data = v_in(0); end
      // TA A105: o_in_ready is low after the first clock edge that sees i_rst; everything must be in reset by then
      @(posedge clk); #(idly); armed = 1;
`ifdef SDFF    // timed netlist: the outputs settle late in the cycle, look at them at the next edge like the official testbench
      fork begin @(posedge clk);
      if (out_valid !== 0) begin xerr = xerr + 1; $display("  PROTO o_out_valid is %b after the first edge in reset", out_valid); end
      if (in_ready !== 0) begin xerr = xerr + 1; $display("  PROTO o_in_ready is %b after the first edge in reset", in_ready); end
      end join_none
`else
      if (out_valid !== 0) begin xerr = xerr + 1; $display("  PROTO o_out_valid is %b after the first edge in reset", out_valid); end
      if (in_ready !== 0) begin xerr = xerr + 1; $display("  PROTO o_in_ready is %b after the first edge in reset", in_ready); end
`endif
      if (rstc > 1) begin repeat (rstc - 1) @(posedge clk); #(idly);
        if (in_ready !== 0 || out_valid !== 0) begin xerr = xerr + 1; $display("  PROTO ready %b valid %b at the end of reset", in_ready, out_valid); end end
      rst = 0; live = 1;
      fork : go
        begin if (!(gap & 144)) repeat (2) @(posedge clk); drive; wait (0); end
        begin wait (nout >= tot); repeat (200) @(posedge clk); fin = 1; end
        begin while (cyc < maxc && (abrt <= 0 || cyc < abrt) && !ahit && !fin) begin @(posedge clk); if (abrt < 0) @(negedge clk or posedge ahit); end rnow = ahit; end
      join_any
      disable go; live = 0;
      if (abrt) res = (err || stbad || xerr || interr) ? "FAIL(aborted)" : "PASS(aborted)"; else if (nout < tot) res = "FAIL(timeout)"; else if (nout > tot) res = "FAIL(extra words)"; else if (err) res = "FAIL(data)";
      else if (stbad) res = "FAIL(state)"; else if (xerr) res = "FAIL(x/protocol)"; else if (interr) res = "FAIL(internal)"; else res = "PASS";
      if (res.substr(0, 3) == "FAIL") fails = fails + 1;
      $display("RUN %s %0d %0d %0d %0d %0d %0d %s cyc=%0d out=%0d/%0d err=%0d state=%0d x=%0d int=%0d", img, seams, gap, rstc, idp, sd, abrt, res, lastcyc, nout, tot, err, stbad, xerr, interr);
    end
    runs = runs + 1;
  endtask
  integer lastcyc;
  // abort -NOOOS: OOO cycles after the N-th entry into state S of the top FSM
`ifdef HASST
  // seen in the middle of the cycle: OOO = 0 means that the reset is sampled at the end of the first cycle in the state
  reg [3:0] ast = 15;
  always @(negedge clk) if (!live) begin ahit = 0; aent = 0; aoff = -1; ast = 15; end
    else if (abrt < 0 && !ahit) begin
      if (aoff > 0) begin aoff = aoff - 1; if (aoff == 0) ahit = 1; end
      else if (u_SCE.st == (-abrt) % 10 && ast != u_SCE.st) begin aent = aent + 1; if (aent == (-abrt) / 10000) begin aoff = ((-abrt) / 10) % 1000; if (aoff == 0) ahit = 1; end end
      ast = u_SCE.st;
    end
`endif
  always @(posedge clk) if (live) begin cyc <= cyc + 1;
    if (out_valid === 1'b1) begin
      if (nout < tot && out_data !== v_gold(nout)) begin err = err + 1; if (err <= 4) $display("  DATA word %0d is %h want %h", nout, out_data, v_gold(nout)); end
      nout = nout + 1; lastcyc = cyc; end
    else if (out_valid !== 1'b0) begin xerr = xerr + 1; if (xerr < 4) $display("  X on o_out_valid, cycle %0d", cyc); end
    if (in_ready !== 1'b1 && in_ready !== 1'b0) begin xerr = xerr + 1; if (xerr < 4) $display("  X on o_in_ready, cycle %0d", cyc); end
  end
  initial begin
    model = !$test$plusargs("NOMODEL"); void'($value$plusargs("MAXC=%d", maxc));
    if (!$value$plusargs("LIST=%s", list)) list = "list.txt";
    fl = $fopen(list, "r"); if (fl == 0) begin $display("no list"); $finish; end
    while (!$feof(fl)) begin rc = $fscanf(fl, "%s %d %d %d %d %d %d\n", img, seams, gap, rstc, idp, sd, abrt); if (rc == 7) one; end
    $display("DONE runs %0d fails %0d", runs, fails); $finish;
  end

  // +VCD=file +V0=cycle +V1=cycle: waves of a window (first run only), input of xfirst.py
  integer v0, v1; string vf;
  initial if ($value$plusargs("VCD=%s", vf)) begin v0 = 0; v1 = 100; void'($value$plusargs("V0=%d", v0)); void'($value$plusargs("V1=%d", v1));
    wait (live && cyc >= v0); $dumpfile(vf); $dumpvars(0, u_SCE); wait (cyc >= v1); $dumpflush; $finish; end

  // ------------------------------------------------------------ macro pins (RTL and netlist): nothing unknown on an enabled macro, except data
  // CEN must be known from the second clock edge of reset on. Snapshot of all macros at the start of the backtrace = compare with the model.
  wire [31:0] cen, wen; wire [31:0][9:0] adr;
  reg snap = 0; genvar g;
  generate
`define MAC(IDX, P) assign cen[IDX] = P.CEN; assign wen[IDX] = P.WEN; assign adr[IDX] = P.A; \
      always @(posedge snap) begin : s integer k; reg [8191:0] x; for (k = 0; k < 1024; k = k + 1) x[8*k +: 8] = P.mem[k]; v_put(IDX, x); end
`ifndef GATE
    for (g = 0; g < 24; g = g + 1) begin : i_ `MAC(g, u_SCE.IMG[g].u_img) end
    for (g = 0; g < 5; g = g + 1) begin : p_ `MAC(24 + g, u_SCE.PTR[g].u_ptr) end
    for (g = 0; g < 3; g = g + 1) begin : w_ `MAC(29 + g, u_SCE.WAL[g].u_wal) end
`else
`include "gate_mac.vh"
`endif
  endgenerate
  reg wrote = 0; integer cnt = 0, m;
  always @(negedge clk) if (armed) for (m = 0; m < 32; m = m + 1)
    if (cen[m] === 1'bx || (cen[m] === 1'b0 && (wen[m] === 1'bx || ^adr[m] === 1'bx))) begin
      if (cen[m] === 1'b0) begin xerr = xerr + 1; if (!said[m]) $display("  X on enabled macro %0d: wen %b a %b, cycle %0d", m, wen[m], adr[m], cyc); said[m] = 1; end   // corrupts the memory model
      else if (wen[m] !== 1'b1) begin xerr = xerr + 1; if (!said[m]) $display("  X on macro %0d: cen x wen %b, cycle %0d", m, wen[m], cyc); said[m] = 1; end
      else begin if (xread == 0) $display("  note: X read enable on macro %0d, cycle %0d", m, cyc); xread = xread + 1; end end
  integer fbad, tused = -1;          // tused: slab that lost its column in this pass
  final $display("EVT plan_other_slab_than_the_model %0d", v_tdiff());
`ifdef HASST       // RTL: the pass is over when the backtrace state is entered; wait until the last memory writes are done (idle), at most 12 cycles
  reg [2:0] stq = 0;
  always @(posedge clk) if (!live) begin cnt <= 0; stq <= 0; end
    else begin stq <= u_SCE.st; if (u_SCE.st == 2 & u_SCE.dc == 3 & u_SCE.shift) tused <= u_SCE.t; if (u_SCE.st == 5 & stq != 5) cnt <= 13; else if (cnt > 1) cnt <= (cnt < 12 & u_SCE.idle === 1'b1) ? 1 : cnt - 1; else cnt <= 0; end
`else
  always @(posedge clk) if (!live) begin wrote <= 0; cnt <= 0; end
    else begin
      if (|(~cen[28:24] & ~wen[28:24])) wrote <= 1;
      if (wrote & |(~cen[28:24] & wen[28:24])) begin wrote <= 0; cnt <= 12; end else if (cnt > 0) cnt <= cnt - 1;
    end
`endif
  always @(negedge clk) if (live & cnt == 1 & model & (stbad == 0)) begin
    snap = 1; #0.001; pass = pass + 1; fbad = v_check(tused); if (fbad) begin stbad = stbad + fbad; $display("  STATE differs from arch.cpp after pass %0d (%0d items), cycle %0d", pass, fbad, cyc); end snap = 0; end
`ifdef FRONT
  generate for (g = 0; g < 8; g = g + 1) begin : fr always @(posedge snap) begin
`ifdef PFRONT   // not for a shared pixel store: there only the pixel reference (scratch_reg/mk_chk_p10.py) compares pixels
    v_front(g, 0, 8, `FRONT.u_pf.`FMEM[g]); v_front(g, 1, 8, `FRONT.u_pg.`FMEM[g]);
`endif
    v_front(g, 2, 14, `FRONT.u_mf.`FMEM[g]); v_front(g, 3, 14, `FRONT.u_mg.`FMEM[g]); v_front(g, 4, 7, `FRONT.u_kg.`FMEM[g]); end end endgenerate
`endif
`include "chk_int.vh"
endmodule
