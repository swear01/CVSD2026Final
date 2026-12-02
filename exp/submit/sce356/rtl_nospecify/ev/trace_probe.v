module sce356_probe;
  // print every value change of the g_sqc[0] path between 95 and 150 ns
  initial begin
    #0;
    $monitor("%8.2f ns clk=%b ldA0=%b gq=%b cq0=%h sqr0=%h", $realtime, testbench.u_SCE.i_clk, testbench.u_SCE.ldA[0],
             testbench.u_SCE.g_sqc[0].gq, testbench.u_SCE.cq[0], testbench.u_SCE.sqr[0]);
    #100 $monitoroff;
  end
endmodule
