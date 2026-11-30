// SCE318 table invariant observer (read-only except the optional stall knob).
// Every granted writer W is tracked per slot (bank,addr):
//   pending  - written by the open table;  committed on o_table_done, dirty on i_cancel/i_rst.
// Invariants:
//   I1 a table writes each slot at most once (no double write inside a table);
//   I2 a completed table wrote exactly popcount(initial todo) slots (no partial table);
//   I3 at every map query start (arch_query_accept) no slot is dirty, i.e. every slot a
//      cancelled table touched has been rewritten by a completed table (fully redone).
// +W318_STALL=n masks map_w_valid for n cycles after each terminal capture (drain-timing knob).
`define WR testbench.u_SCE.u_scan.map_write
`define SC testbench.u_SCE.u_scan
module w318_inv;
  byte state [int];                 // 1 pending, 2 dirty (absent = clean/committed)
  int  pend [$];
  int  init_cnt = 0, wr_cnt = 0, stall = 0, left = 0, cyc = 0;
  int  i1 = 0, i2 = 0, i3 = 0, tables = 0, cancels = 0, queries = 0, dirty_max = 0;
  int  last_done = -1000, off_hist [int], open_hist [int];
  initial void'($value$plusargs("W318_STALL=%d", stall));
  bit dbg = 0;
  initial dbg = $test$plusargs("W318_TRACE");
  always @(posedge testbench.clk) if (testbench.rst === 1'b0) begin : chk
    int n;
    cyc++;
    for (int b = 0; b < 24; b++)
      if (`SC.map_w_valid[b] === 1'b1 && `SC.map_w_grant[b] === 1'b1) begin
        int key; key = b*1024 + `SC.map_w_addr[10*b+:10];
        if (state.exists(key) && state[key] == 1) begin i1++; if (i1 <= 5) $display("W318I I1 double write cyc=%0d bank=%0d addr=%0d", cyc, b, `SC.map_w_addr[10*b+:10]); end
        state[key] = 1; pend.push_back(key); wr_cnt++;
        if (dbg) $display("W318IW %0d %0d %0d", cyc, b, `SC.map_w_addr[10*b+:10]);
      end
    if (`WR.i_cancel === 1'b1 || `WR.i_rst === 1'b1) begin
      if (`WR.i_cancel === 1'b1) begin
        cancels++; n = cyc - last_done; if (n >= -16 && n <= 16) off_hist[n] = off_hist.exists(n) ? off_hist[n]+1 : 1;
        // cancel while a table is draining: key = -(slots still to write) (negative offset to its drain completion)
        if (`WR.open === 1'b1) begin n = -$countones(`WR.todo); open_hist[n] = open_hist.exists(n) ? open_hist[n]+1 : 1; end
        else open_hist[1] = open_hist.exists(1) ? open_hist[1]+1 : 1;
      end
      foreach (pend[i]) state[pend[i]] = 2;
      pend.delete(); wr_cnt = 0;
    end else if (`WR.o_table_done === 1'b1) begin
      tables++; last_done = cyc;
      if (wr_cnt != init_cnt) begin i2++; if (i2 <= 5) $display("W318I I2 partial table cyc=%0d wrote=%0d init=%0d", cyc, wr_cnt, init_cnt); end
      foreach (pend[i]) state.delete(pend[i]);
      pend.delete(); wr_cnt = 0;
    end
`ifdef W318_LOADSIG   // pipelined writer (w6+): the table loads at P3
    if (`WR.load_first === 1'b1 && `WR.i_cancel !== 1'b1) init_cnt = $countones(`WR.init_todo);
`else
    if (`WR.capture_group === 1'b1 && `WR.first_group === 1'b1 && `WR.i_cancel !== 1'b1) init_cnt = $countones(`WR.work_todo);
`endif
    if (`SC.arch_query_accept === 1'b1) begin
      int d; d = 0; queries++;
      foreach (state[k]) if (state[k] == 2) d++;
      if (d > dirty_max) dirty_max = d;
      if (d != 0) begin i3++; if (i3 <= 5) $display("W318I I3 query with %0d dirty slots cyc=%0d", d, cyc); end
    end
  end
  // drain-timing knob: hold the writer's requests off the arbiter after each terminal capture
  always @(posedge testbench.clk) if (stall > 0 && testbench.rst === 1'b0) begin
    if (`WR.capture_group === 1'b1) left = stall;
    else if (left > 0) left--;
  end
  // applied at negedge so every posedge sampler (design and observers) sees a stable value
  always @(negedge testbench.clk) if (stall > 0) begin
    if (left > 0) force `SC.map_w_valid = 24'd0; else release `SC.map_w_valid;
  end
  final begin
    string h; h = "";
    foreach (off_hist[k]) h = {h, $sformatf(" %0d:%0d", k, off_hist[k])};
    h = {h, " open-remaining(1=closed):"};
    foreach (open_hist[k]) h = {h, $sformatf(" %0d:%0d", k, open_hist[k])};
    $display("W318I stall=%0d tables=%0d cancels=%0d queries=%0d I1=%0d I2=%0d I3=%0d dirty_max=%0d cancel-minus-lastdone:%s",
             stall, tables, cancels, queries, i1, i2, i3, dirty_max, h);
  end
endmodule
