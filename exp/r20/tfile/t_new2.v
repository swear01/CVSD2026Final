// new T: 64 words x 14 latches, in place (word m = rows 2m+1, 2m+2), one hand ICG per word, NRP read trees (registered outputs)
module t_new #(parameter NRP = 2) (input clk, input we, input [5:0] wa, input [13:0] wd, input [5:0] ra_i, input [5:0] rb_i,
              output reg [13:0] qa, output reg [13:0] qb);
    reg [5:0] ra, rb; always @(posedge clk) begin ra <= ra_i; rb <= rb_i; end
    reg [5:0] wa_q; reg we_q; reg [13:0] wdq0, wdq1;
    always @(posedge clk) begin wa_q <= wa; we_q <= we; wdq0 <= wd; wdq1 <= wd; end
    wire [13:0] W [0:63];
    genvar m;
    generate for (m = 0; m < 64; m = m + 1) begin : g
        wire gc;
        TLATNCAX2 u_fcg (.ECK(gc), .E(we_q && (wa_q == m)), .CK(clk));
        reg [13:0] l;
        always @* if (gc) l = (m < 32) ? wdq0 : wdq1;
        assign W[m] = l;
    end endgenerate
    always @(posedge clk) begin
        qa <= W[ra];
        if (NRP == 2) qb <= W[rb]; else qb <= 14'd0;
    end
endmodule
