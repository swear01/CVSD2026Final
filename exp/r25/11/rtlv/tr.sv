// Write-trace hash (extra top module, RTL only). Order-independent sum of mixed (cycle, bank, A, D) over every enabled write of the
// 24 IMG and 4 PTR SRAMs (pins sampled at negedge = what the next posedge stores), plus the CKTR events (checkpoint write
// ckg / ckt: p, row, q; S_ARG cycles: p, ckpe, ckv, lk, lk_n). Printed at out_end: TRH <events> <hash>.
module tr;
  reg [63:0] h; integer n, cyc;
  function [63:0] mix(input [63:0] v);
    reg [63:0] z;
    begin z = v + 64'h9E3779B97F4A7C15; z = (z ^ (z >> 30)) * 64'hBF58476D1CE4E5B9; z = (z ^ (z >> 27)) * 64'h94D049BB133111EB; mix = z ^ (z >> 31); end
  endfunction
  initial begin h = 64'd0; n = 0; cyc = 0; end
  always @(posedge testbench.clk) cyc = cyc + 1;
  genvar g;
  generate for (g = 0; g < 24; g = g + 1) begin : I
    localparam [7:0] GB = g;
    always @(negedge testbench.clk) if (testbench.u_SCE.G_IMG[g].u_img.CEN === 1'b0 && testbench.u_SCE.G_IMG[g].u_img.WEN === 1'b0) begin
      h = h + mix({cyc[31:0], GB, testbench.u_SCE.G_IMG[g].u_img.A, 6'd0, testbench.u_SCE.G_IMG[g].u_img.D}); n = n + 1; end
  end endgenerate
  generate for (g = 0; g < 4; g = g + 1) begin : P
    localparam [7:0] GB = 8'd64 + g;
    always @(negedge testbench.clk) if (testbench.u_SCE.G_PTR[g].u_ptr.CEN === 1'b0 && testbench.u_SCE.G_PTR[g].u_ptr.WEN === 1'b0) begin
      h = h + mix({cyc[31:0], GB, testbench.u_SCE.G_PTR[g].u_ptr.A, 6'd0, testbench.u_SCE.G_PTR[g].u_ptr.D}); n = n + 1; end
  end endgenerate
  always @(negedge testbench.clk) begin
    if (testbench.u_SCE.ckg || testbench.u_SCE.ckt) begin
      h = h + mix(mix({cyc[31:0], 8'hC0, 8'd0 + testbench.u_SCE.p, 7'd0 + testbench.u_SCE.ckrw, 6'd0, testbench.u_SCE.ckg, testbench.u_SCE.ckt}) ^ {32'd0, testbench.u_SCE.ckq}); n = n + 1; end
    if (testbench.u_SCE.so[3])
      begin h = h + mix({cyc[31:0], 8'hA0, 8'd0 + testbench.u_SCE.p, 12'd0, testbench.u_SCE.ckpe, testbench.u_SCE.ckv, testbench.u_SCE.lk, testbench.u_SCE.lk_n}); n = n + 1; end
  end
  initial begin wait (testbench.out_end === 1'b1); $display("TRH %0d %h", n, h); end
endmodule
