// Observation-only top: per-edge pin trace (A0 pins + 24 macro pins) and seam-coordinate log.
module trc;
  integer fp, fs, e = 0;
  initial begin fp = $fopen("pins.trace","w"); fs = $fopen("seams.trace","w"); end
  always @(posedge testbench.clk) begin
    e = e + 1;
    if (testbench.rst === 1'b0) begin
      $fwrite(fp, "%0d %b %b %h", e, testbench.in_ready, testbench.out_valid, testbench.out_data);
      for (int b = 0; b < 24; b++) begin
        case (b)
`define B(n) n: $fwrite(fp, " %b%b%h%h", testbench.u_SCE.u_banks.banks[n].memory.CEN, testbench.u_SCE.u_banks.banks[n].memory.WEN, testbench.u_SCE.u_banks.banks[n].memory.A, testbench.u_SCE.u_banks.banks[n].memory.D);
          `B(0) `B(1) `B(2) `B(3) `B(4) `B(5) `B(6) `B(7) `B(8) `B(9) `B(10) `B(11)
          `B(12) `B(13) `B(14) `B(15) `B(16) `B(17) `B(18) `B(19) `B(20) `B(21) `B(22) `B(23)
        endcase
      end
      $fwrite(fp, "\n");
      if (testbench.u_SCE.u_scan.history.i_top_valid === 1'b1)
        $fwrite(fs, "%0d top p%0d x%0d\n", e, testbench.u_SCE.u_scan.history.o_pending, testbench.u_SCE.u_scan.history.i_top_x);
      for (int u = 0; u < 2; u++)
        if (testbench.u_SCE.u_scan.history.i_result_valid[u] === 1'b1)
          $fwrite(fs, "%0d u%0d p%0d y%0d n%0d x%h\n", e, u, testbench.u_SCE.u_scan.history.o_pending,
                  testbench.u_SCE.u_scan.history.i_result_y[7*u+:7], testbench.u_SCE.u_scan.history.i_result_count[3*u+:3],
                  testbench.u_SCE.u_scan.history.i_result_x[32*u+:32]);
    end
  end
  final begin $fclose(fp); $fclose(fs); end
endmodule
