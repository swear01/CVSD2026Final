// SCE318 read-only observer: per-cycle digest of the compact63 writer W/grant stream
// and of every bank request/ready/response pin (cycle index folded in).
module w318_obs;
  longint unsigned hw = 64'hcbf29ce484222325, hb = 64'h84222325cbf29ce4;
  integer cyc = 0, nw = 0, ng = 0, nreq = 0;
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
      end
      if (testbench.u_SCE.u_banks.i_req_valid !== 24'd0 || testbench.u_SCE.u_banks.o_rsp_valid !== 24'd0) begin
        hb = mix(hb, {cyc, testbench.u_SCE.u_banks.i_hold, testbench.u_SCE.u_banks.i_req_valid, testbench.u_SCE.u_banks.i_req_write,
                       testbench.u_SCE.u_banks.i_req_addr, testbench.u_SCE.u_banks.i_req_data, testbench.u_SCE.u_banks.i_req_tag,
                       testbench.u_SCE.u_banks.o_rsp_valid});
        nreq += $countones(testbench.u_SCE.u_banks.i_req_valid);
      end
    end
  end
  final $display("W318 cyc=%0d wdig=%016h nw=%0d ngrant=%0d bdig=%016h nreq=%0d", cyc, hw, nw, ng, hb, nreq);
endmodule
