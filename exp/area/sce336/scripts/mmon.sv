module mmon;   // SCE336: M statistics over valid DP lanes: max M, max row span (max-min within one row of one pass), max |M(j)-M(j+1)| inside a chunk
  integer mx = 0, sp = 0, nd = 0, rmin, rmax, k, v, w, prevrow = -1;
  always @(posedge testbench.u_SCE.i_clk) if (testbench.u_SCE.s3v && !testbench.u_SCE.rq_c) begin
    if (testbench.u_SCE.s3row != prevrow) begin
      if (prevrow >= 0 && rmax - rmin > sp) sp = rmax - rmin;
      rmin = 1 << 20; rmax = 0; prevrow = testbench.u_SCE.s3row;
    end
    for (k = 0; k < 24; k = k + 1) if (!testbench.u_SCE.padm[k] && testbench.u_SCE.bs2[k] != 15'h7FFF) begin
      v = testbench.u_SCE.bs2[k];
      if (v > mx) mx = v; if (v < rmin) rmin = v; if (v > rmax) rmax = v;
      if (k < 23 && !testbench.u_SCE.padm[k + 1] && testbench.u_SCE.bs2[k + 1] != 15'h7FFF) begin
        w = testbench.u_SCE.bs2[k + 1];
        if (v - w > nd) nd = v - w;
        if (w - v > nd) nd = w - v;
      end
    end
  end
  final $display("MMON max %0d span %0d nbr %0d", mx, sp, nd);
endmodule
