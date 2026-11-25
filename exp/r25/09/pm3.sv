// State-run trace (extra top module, RTL only): prints "TR st len" for the first 40 runs after S_IN and per-DP-pass idle/rd/wr
module pm3;
  integer runs, len, cyc, rd, wr, idl; reg [3:0] prev; reg on;
  initial begin runs = 0; len = 0; on = 0; prev = 0; rd = 0; wr = 0; idl = 0; end
  always @(posedge testbench.clk) begin
    if (testbench.u_SCE.st != 4'd0 && !on && testbench.rst === 1'b0) on = 1;
    if (on && !testbench.out_end) begin
      if (testbench.u_SCE.st != prev) begin
        if (runs < 48) $display("TR %0d %0d rd=%0d wr=%0d", prev, len, rd, wr);
        runs = runs + 1; len = 0; rd = 0; wr = 0;
      end
      len = len + 1;
      if (testbench.u_SCE.img_rd) rd = rd + 1;
      if (testbench.u_SCE.dp_wr) wr = wr + 1;
      prev = testbench.u_SCE.st;
    end
  end
endmodule
