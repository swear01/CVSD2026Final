module dnmon;   // SCE336: cycles from the last argmin activity (gm / upd / bvp) to the DN cycle of S_DRN (min over passes)
  integer cyc = 0, lg = 0, mn = 1000, n = 0;
  always @(posedge testbench.u_SCE.i_clk) begin
    cyc = cyc + 1;
    if (testbench.u_SCE.gm || testbench.u_SCE.bvp != 0) lg = cyc;
    if (testbench.u_SCE.st == 4'd8 && testbench.u_SCE.dn == 4'd8 && !testbench.u_SCE.rq_c) begin n = n + 1; if (cyc - lg < mn) mn = cyc - lg; end
  end
  final $display("DNMON min_gap %0d drains %0d", mn, n);
endmodule
