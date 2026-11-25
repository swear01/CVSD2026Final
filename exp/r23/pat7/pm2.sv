module pm2;
  integer n, pass, pst; reg [3:0] prev;
  initial begin n=0; pass=0; prev=0; end
  always @(posedge testbench.clk) begin
    if (testbench.u_SCE.st == 4'd2) begin
      if (prev != 4'd2) begin if (pass>0) $display("PASS %0d wr=%0d cyc=%0d", pass, pst, n); pass=pass+1; n=0; pst=testbench.u_SCE.wrp; end
      n = n + 1;
    end
    prev <= testbench.u_SCE.st;
  end
  initial begin wait (testbench.out_end === 1'b1); $display("PASS %0d wr=%0d cyc=%0d", pass, pst, n); end
endmodule
