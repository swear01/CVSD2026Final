// Each group has a common row/word. Physical masks enumerate every command
// and D is in physical-bank order. Only accepted RAW traffic is logged.
module sce280_wb_traffic (
    input logic i_clk,i_rst,accepted,
    input logic [3:0] state,
    input logic [1:0] job,
    input logic [7:0] width,
    input logic [6:0] row,
    input logic [23:0] raw_p_valid, o_bank_valid, o_bank_write,
    input logic [239:0] raw_p_addr,
    input logic [191:0] raw_p_data
);
    int edge_count;
    bit saw_reset;
    always @(posedge i_clk) begin
        int word_index;
        if (i_rst) begin
            edge_count=0;
            saw_reset=1;
        end else if (saw_reset) begin
            if (accepted) begin
                word_index=-1;
                for (int b=0;b<24;b++) if (raw_p_valid[b]) begin
                    if (word_index>=0 && word_index!=int'(raw_p_addr[10*b+:3]))
                        $fatal(1,"RAW vector contains two word owners");
                    if (raw_p_addr[10*b+3+:7]!=row)
                        $fatal(1,"RAW vector contains another row");
                    if (!o_bank_valid[b]) $fatal(1,"unaccepted RAW bank %0d",b);
                    word_index=int'(raw_p_addr[10*b+:3]);
                end
                $display("W280 %0d %0d %0d %0d %0d %0d %06h %06h %048h", edge_count,
                         188-int'(width),state,job,row,word_index,
                         raw_p_valid,o_bank_write&raw_p_valid,raw_p_data);
            end
            edge_count++;
        end
    end
endmodule

// RAW reads can be ahead of DP. Lane zero carries their logical row even
// when its pixel is filtered. Sparse WB writes still belong to the DP row.
bind sce255_raw_full_scan sce280_wb_traffic wb_traffic (
    .row(write_cmd ? row : raw_addr[3+:7]), .*
);
