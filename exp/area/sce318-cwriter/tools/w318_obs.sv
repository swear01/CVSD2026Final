// SCE318 read-only observer: per-cycle digest of the compact63 writer W/grant stream
// and of every bank request/ready/response pin (cycle index folded in).
module w318_obs;
  longint unsigned hw = 64'hcbf29ce484222325, hb = 64'h84222325cbf29ce4;
  integer cyc = 0, nw = 0, ng = 0, nreq = 0;
  longint unsigned mset = 0;   // order-free sum of granted W (bank, addr, data) hashes
  longint unsigned tpend = 0, tset = 0;   // same, per table: dropped on i_cancel/i_rst, committed on o_table_done
  integer ntab = 0;
  bit trace = 0;
  initial trace = $test$plusargs("W318_TRACE");
  integer tfrom = -1, tto = -1;
  initial begin void'($value$plusargs("W318_FROM=%d", tfrom)); void'($value$plusargs("W318_TO=%d", tto)); end
  always @(posedge testbench.clk) if (testbench.rst === 1'b0 && cyc >= tfrom && cyc <= tto)
    $display("W318P %0d cancel=%b v=%b rdy=%b row=%0d x=%0d todo=%0d open=%b done=%b wv=%h g=%h q=%b",
      cyc, testbench.u_SCE.u_scan.map_write.i_cancel, testbench.u_SCE.u_scan.map_write.i_s3_valid,
      testbench.u_SCE.u_scan.map_write.o_s3_ready, testbench.u_SCE.u_scan.map_write.i_s3_row, testbench.u_SCE.u_scan.map_write.i_s3_x,
      $countones(testbench.u_SCE.u_scan.map_write.todo), testbench.u_SCE.u_scan.map_write.open, testbench.u_SCE.u_scan.map_write.o_table_done,
      testbench.u_SCE.u_scan.map_w_valid, testbench.u_SCE.u_scan.map_w_grant, testbench.u_SCE.u_scan.map_write.o_quiescent);
  function automatic longint unsigned wh(int b, logic [9:0] a, logic [7:0] d);
    longint unsigned h = 64'h9e3779b97f4a7c15 ^ {b[7:0], a, d};
    h = (h ^ (h >> 31)) * 64'hbf58476d1ce4e5b9; h = (h ^ (h >> 27)) * 64'h94d049bb133111eb;
    return h ^ (h >> 31);
  endfunction
  function automatic longint unsigned mix(longint unsigned h, logic [1023:0] v);
    for (int i = 0; i < 1024; i += 32) begin h = (h ^ longint'(v[i+:32])) * 64'h100000001b3; h ^= h >> 29; end
    return h;
  endfunction
  always @(posedge testbench.clk) begin
    if (testbench.rst === 1'b0) begin
      cyc++;
      if (testbench.u_SCE.u_scan.map_w_valid !== 24'd0 || testbench.u_SCE.u_scan.map_writer_ready !== 1'b1) begin
        hw = mix(hw, {cyc, testbench.u_SCE.u_scan.map_writer_ready, testbench.u_SCE.u_scan.map_w_valid,
                       testbench.u_SCE.u_scan.map_w_addr, testbench.u_SCE.u_scan.map_w_data, testbench.u_SCE.u_scan.map_w_grant});
        nw += $countones(testbench.u_SCE.u_scan.map_w_valid); ng += $countones(testbench.u_SCE.u_scan.map_w_grant);
        for (int b = 0; b < 24; b++)
          if (testbench.u_SCE.u_scan.map_w_valid[b] === 1'b1 && testbench.u_SCE.u_scan.map_w_grant[b] === 1'b1)
          begin
            mset += wh(b, testbench.u_SCE.u_scan.map_w_addr[10*b+:10], testbench.u_SCE.u_scan.map_w_data[8*b+:8]);
            tpend += wh(b, testbench.u_SCE.u_scan.map_w_addr[10*b+:10], testbench.u_SCE.u_scan.map_w_data[8*b+:8]);
            if (trace) $display("W318T %0d %0d %0d %0d", cyc, b, testbench.u_SCE.u_scan.map_w_addr[10*b+:10], testbench.u_SCE.u_scan.map_w_data[8*b+:8]);
          end
      end
      if (testbench.u_SCE.u_banks.i_req_valid !== 24'd0 || testbench.u_SCE.u_banks.o_rsp_valid !== 24'd0) begin
        hb = mix(hb, {cyc, testbench.u_SCE.u_banks.i_hold, testbench.u_SCE.u_banks.i_req_valid, testbench.u_SCE.u_banks.i_req_write,
                       testbench.u_SCE.u_banks.i_req_addr, testbench.u_SCE.u_banks.i_req_data, testbench.u_SCE.u_banks.i_req_tag,
                       testbench.u_SCE.u_banks.o_rsp_valid});
        nreq += $countones(testbench.u_SCE.u_banks.i_req_valid);
      end
    end
  end
  always @(posedge testbench.clk) if (testbench.rst === 1'b0) begin
    #0;
    if (testbench.u_SCE.u_scan.map_write.i_cancel === 1'b1 || testbench.u_SCE.u_scan.map_write.i_rst === 1'b1) tpend = 0;
    else if (testbench.u_SCE.u_scan.map_write.o_table_done === 1'b1) begin tset += tpend; tpend = 0; ntab++; end
  end
  final $display("W318C tables=%0d tset=%016h", ntab, tset);
  final $display("W318 cyc=%0d wdig=%016h nw=%0d ngrant=%0d bdig=%016h nreq=%0d wset=%016h", cyc, hw, nw, ng, hb, nreq, mset);
endmodule
