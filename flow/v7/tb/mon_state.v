module mon_state;
`define S testbench.u_SCE
integer s, l, i, f; reg [31:0] h; reg [7:0] im [0:127][0:7][0:23];
reg [7:0] pm [0:4][0:1023]; reg [7:0] wm [0:2][0:1023]; reg [7:0] by; reg [2:0] pr; reg [1:0] a, b; reg [23:0] wd; genvar g; reg dump = 0;
generate for (g = 0; g < 24; g = g + 1) begin : c
  integer r, q;
  always @(posedge dump) for (r = 0; r < 128; r = r + 1) for (q = 0; q < 8; q = q + 1) im[r][q][r > 63 ? 23 - g : g] = `S.IMG[g].u_img.mem[r*8+q];
end
for (g = 0; g < 5; g = g + 1) begin : pp integer r; always @(posedge dump) for (r = 0; r < 1024; r = r + 1) pm[g][r] = `S.PTR[g].u_ptr.mem[r]; end
for (g = 0; g < 3; g = g + 1) begin : ww integer r; always @(posedge dump) for (r = 0; r < 1024; r = r + 1) wm[g][r] = `S.WAL[g].u_wal.mem[r]; end
endgenerate
initial f = $fopen("state.txt", "w");
always @(negedge testbench.clk) if (`S.md_) begin dump = 1; #0.01;
  for (s = 0; s < 8; s = s + 1) for (l = 0; l < `S.w[s]; l = l + 1)
    $fdisplay(f, "%0d %0d %0d %0d %0d %0d %0d %0d %0d", `S.seam + 1, s, l, `S.u_dp.u_pf.mem[s][8*l +: 8], `S.u_dp.u_pg.mem[s][8*l +: 8], `S.u_dp.u_mf.mem[s][14*l +: 14], `S.u_dp.u_mg.mem[s][14*l +: 14], `S.u_dp.u_kg.mem[s][7*l+1 +: 6], `S.u_dp.u_kg.mem[s][7*l]);
  for (i = 0; i < 128; i = i + 1) for (s = 0; s < 8; s = s + 1) begin h = 0; for (l = 0; l < `S.w[s]; l = l + 1) h = h * 31 + im[i][s][l]; $fdisplay(f, "I %0d %0d %0d %0d", `S.seam + 1, i, s, h); end
  for (i = 1; i < 128; i = i + 1) for (s = 0; s < 8; s = s + 1) begin $fwrite(f, "P %0d %0d %0d ", `S.seam + 1, i, s);
    for (l = 0; l < `S.w[s]; l = l + 1) begin by = pm[((l / 5) + i) % 5][i*8+s]; pr = (l % 5) < 2 ? by[2:0] : by[5:3]; a = pr < 3 ? 0 : pr < 6 ? 1 : 2; b = pr < 3 ? pr : pr < 6 ? pr - 3 : pr == 7 ? 2 : 0;
      $fwrite(f, "%0d", (l % 5) == 4 ? by[7:6] : ((l % 5) & 1) ? b : a); end $fwrite(f, "\n"); end
  for (i = 0; i < 128; i = i + 1) for (s = 1; s < 7; s = s + 1) begin wd = {wm[2][i*8+s], wm[1][i*8+s], wm[0][i*8+s]}; pr = wd[16:14]; a = pr < 3 ? 0 : pr < 6 ? 1 : 2; b = pr < 3 ? pr : pr < 6 ? pr - 3 : pr == 7 ? 2 : 0;
    $fdisplay(f, "L %0d %0d %0d %0d %0d %0d %0d %0d", `S.seam + 1, i, s, wd[13:0], a, b, wd[23:18] + (wd[23:17] != 0 ? 65 : 0), wd[17]); end
  dump = 0; end
endmodule
