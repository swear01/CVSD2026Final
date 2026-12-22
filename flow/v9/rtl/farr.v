// DP frontier storage: 8 slabs x 24 lanes x W bits. Selects are one-hot or zero (zero reads 0). wd is always a register output.
// Port 0 reads lane 0 only (farr8, farr14) or all lanes (farr7). A write at an edge is visible in the next cycle.
// One module per width: the course flow (read_file) builds default parameters only.
module farr14 #(parameter W = 14, P = 14) (
    input clk, input [7:0] we, input [24*W-1:0] wd,
    input [7:0] re, output [24*W-1:0] rd, input [7:0] re0, output [P-1:0] rd0);
    reg [24*W-1:0] mem [0:7];
    reg [24*W-1:0] a; reg [P-1:0] b; integer s;
    always @* begin a = 0; b = 0; for (s = 0; s < 8; s = s + 1) begin a = a | ({24*W{re[s]}} & mem[s]); b = b | ({P{re0[s]}} & mem[s][P-1:0]); end end
    assign rd = a; assign rd0 = b;
    // Slab 7 starts with twenty lanes and never grows.
    always @(posedge clk) begin
        for (s = 0; s < 7; s = s + 1) if (we[s]) mem[s] <= wd;
        if (we[7]) mem[7] <= {{4*W{1'b0}},wd[20*W-1:0]};
    end
endmodule
module farr8 #(parameter W = 8, P = 8) (
    input clk, input [7:0] we, input [24*W-1:0] wd,
    input [7:0] re, output [24*W-1:0] rd, input [7:0] re0, output [P-1:0] rd0);
    reg [24*W-1:0] mem [0:7];
    reg [24*W-1:0] a; reg [P-1:0] b; integer s;
    always @* begin a = 0; b = 0; for (s = 0; s < 8; s = s + 1) begin a = a | ({24*W{re[s]}} & mem[s]); b = b | ({P{re0[s]}} & mem[s][P-1:0]); end end
    assign rd = a; assign rd0 = b;
    // Store the last pixel from lane 23 in lane 19 of slab 7.
    always @(posedge clk) begin
        for (s = 0; s < 7; s = s + 1) if (we[s]) mem[s] <= wd;
        if (we[7]) mem[7] <= {{4*W{1'b0}},wd[24*W-1:23*W],wd[19*W-1:0]};
    end
endmodule
module farr7 #(parameter W = 7, P = 24*7) (
    input clk, input [7:0] we, input [24*W-1:0] wd,
    input [7:0] re, output [24*W-1:0] rd, input [7:0] re0, output [P-1:0] rd0,
    input [7:0] re1, output [W-1:0] rd1);
    reg [24*W-1:0] mem [0:7];
    reg [24*W-1:0] a; reg [P-1:0] b; reg [W-1:0] c; integer s;
    always @* begin a = 0; b = 0; c = 0; for (s = 0; s < 8; s = s + 1) begin a = a | ({24*W{re[s]}} & mem[s]); b = b | ({P{re0[s]}} & mem[s][P-1:0]); c = c | ({W{re1[s]}} & mem[s][W-1:0]); end end
    assign rd = a; assign rd0 = b; assign rd1 = c;
    // At most nineteen gaps in slab 7: no gap at the image edge.
    always @(posedge clk) begin
        for (s = 0; s < 7; s = s + 1) if (we[s]) mem[s] <= wd;
        if (we[7]) mem[7] <= {{5*W{1'b0}},wd[19*W-1:0]};
    end
endmodule
