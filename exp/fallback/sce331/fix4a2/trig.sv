module trig;   // SCE331: count right-edge-veto events where the ship loads the cached argmin prefix (lk_n=1, bclN=1)
  integer n = 0;
  always @(posedge testbench.u_SCE.i_clk)
    if (testbench.u_SCE.bt_done && testbench.u_SCE.lk_n && testbench.u_SCE.bclN && !testbench.u_SCE.rq_c) n = n + 1;
  final $display("TRIG %0d", n);
endmodule
