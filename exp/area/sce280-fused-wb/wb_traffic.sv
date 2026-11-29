// A mixed edge can emit several address/op groups. Masks enumerate each command
// and D is in physical-bank order. Only accepted RAW traffic is logged.
module sce280_wb_traffic (
    input logic i_clk,i_rst,accepted,
    input logic [3:0] state,
    input logic [1:0] job,
    input logic [7:0] width,
    input logic [23:0] raw_p_valid, o_bank_valid, o_bank_write,
    input logic [239:0] raw_p_addr,
    input logic [191:0] raw_p_data
);
    int edge_count;
    bit saw_reset;
    always @(posedge i_clk) begin
        logic [23:0] remaining, group;
        if (i_rst) begin
            edge_count=0;
            saw_reset=1;
        end else if (saw_reset) begin
            if (accepted) begin
                remaining=raw_p_valid & o_bank_valid;
                for (int b=0;b<24;b++) if (remaining[b]) begin
                    group='0;
                    for (int k=b;k<24;k++)
                        if (remaining[k] && raw_p_addr[10*k+:10]==raw_p_addr[10*b+:10] &&
                            o_bank_write[k]==o_bank_write[b]) group[k]=1'b1;
                    $display("W280 %0d %0d %0d %0d %0d %0d %06h %06h %048h",edge_count,
                             188-int'(width),state,job,raw_p_addr[10*b+3+:7],raw_p_addr[10*b+:3],
                             group,o_bank_write&group,raw_p_data);
                    remaining=remaining&~group;
                end
            end
            edge_count++;
        end
    end
endmodule

bind sce255_raw_full_scan sce280_wb_traffic wb_traffic (.*);
