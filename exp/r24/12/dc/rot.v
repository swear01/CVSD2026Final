// r24-12 stand-in kernel: read rotator + write rotator + 6 group chunk-address adders.
module rot(input clk, input [191:0] rd_i, input [191:0] wd_i, input [2:0] o_i, input [2:0] c_i, input [20:0] q_i,
           output reg [191:0] rd_o, output reg [191:0] wd_o, output reg [17:0] ga_o);
  reg [191:0] rd, wd; reg [2:0] o, c; reg [20:0] q;
  always @(posedge clk) begin rd<=rd_i; wd<=wd_i; o<=o_i; c<=c_i; q<=q_i; end
  integer g; reg [191:0] rn, wn; reg [17:0] gn; reg [5:0] t;
  always @* begin
    for (g=0; g<6; g=g+1) begin
      t = g + o; if (t>=6) t = t-6;           // physical group holding logical group g
      rn[32*g +: 32] = rd[32*t +: 32];
      t = g + 6 - o; if (t>=6) t = t-6;       // write: logical -> physical
      wn[32*g +: 32] = wd[32*t +: 32];
      gn[3*g +: 3] = c + ((g + o) >= 6) + q[3*g +: 3]; // 3-bit group chunk address = base chunk + wrap carry
    end
  end
  always @(posedge clk) begin rd_o<=rn; wd_o<=wn; ga_o<=gn; end
endmodule
