// Phase monitor (extra top module; RTL only): cycles per SCE state, DP split by write-back pass, per pass-4 write-back total
module pm;
  integer cnt [0:15]; integer dpw, dpn, i, started;
  initial begin for (i = 0; i < 16; i = i + 1) cnt[i] = 0; dpw = 0; dpn = 0; started = 0; end
  always @(posedge testbench.clk) begin
    if (testbench.rst === 1'b0 && !testbench.out_end) started = 1;
    if (started && !testbench.out_end) begin
      cnt[testbench.u_SCE.st] = cnt[testbench.u_SCE.st] + 1;
      if (testbench.u_SCE.st == 4'd2) begin if (testbench.u_SCE.wrp) dpw = dpw + 1; else dpn = dpn + 1; end
    end
  end
  initial begin
    wait (testbench.out_end === 1'b1);
    $display("PM IN=%0d PREP=%0d DP=%0d(wr=%0d rd=%0d) ARG=%0d BT=%0d OUT=%0d TAIL=%0d DRN=%0d PRE=%0d END=%0d",
      cnt[0], cnt[1], cnt[2], dpw, dpn, cnt[3], cnt[4], cnt[5], cnt[7], cnt[8], cnt[9], cnt[6]);
  end
endmodule
