// read-path compaction network: out[O] = win[O + #{t_k <= base + O}], thresholds sorted ascending (rank k), NL ranks
module rnet #(parameter NL = 4) (
    input              clk,
    input  [8*(24+NL)-1:0] win_i,     // 24 + NL stored pixels starting at the chunk's stored base
    input  [8*NL-1:0]  th_i,          // per-rank thresholds (current-row, sorted)
    input  [7:0]       base_i,        // output column of lane 0
    input  [NL-1:0]    tok_i,         // rank valid (k < pend)
    output reg [8*24-1:0] out_o
);
    reg [8*(24+NL)-1:0] win; reg [8*NL-1:0] th; reg [7:0] base; reg [NL-1:0] tok;
    always @(posedge clk) begin win <= win_i; th <= th_i; base <= base_i; tok <= tok_i; end
    integer o, k;
    reg [NL:0] therm; reg [8:0] rel; reg [7:0] px;
    always @(posedge clk) begin
        for (o = 0; o < 24; o = o + 1) begin
            // thermometer: rank k counts if t_k <= base + o (sorted, so therm is a prefix of ones)
            for (k = 0; k < NL; k = k + 1) begin
                rel = {1'b0, th[8*k +: 8]} - {1'b0, base};
                therm[k] = tok[k] && !rel[8] && (rel[7:0] <= o);
            end
            px = win[8*o +: 8];
            for (k = 0; k < NL; k = k + 1) if (therm[k]) px = win[8*(o+k+1) +: 8];
            out_o[8*o +: 8] <= px;
        end
    end
endmodule
