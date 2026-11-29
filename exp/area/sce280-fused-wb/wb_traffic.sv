// Each printed group has a common row/word. Physical masks enumerate every command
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
        int word_index, row_index;
        logic [23:0] word_lanes [0:7];
        logic [23:0] wrap_mask, frontier_mask;
        bit mixed;
        if (i_rst) begin
            edge_count=0;
            saw_reset=1;
        end else if (saw_reset) begin
            if (accepted) begin
                word_index=-1;
                row_index=-1;
                mixed=0;
                foreach (word_lanes[k]) word_lanes[k]=0;
                for (int b=0;b<24;b++) if (raw_p_valid[b]) begin
                    word_lanes[raw_p_addr[10*b+:3]][b]=1'b1;
                    if (word_index>=0 && word_index!=int'(raw_p_addr[10*b+:3])) mixed=1;
                    if (row_index>=0 && int'(raw_p_addr[10*b+3+:7])!=row_index)
                        $fatal(1,"RAW vector contains another row");
                    if (!o_bank_valid[b]) $fatal(1,"unaccepted RAW bank %0d",b);
                    word_index=int'(raw_p_addr[10*b+:3]);
                    row_index=int'(raw_p_addr[10*b+3+:7]);
                end
                if (mixed) begin
                    // Left-skip chunk 3 combines the wrap quartet at word 0 and
                    // columns 94/95 at word 3. Rotation is by 12 on odd rows.
                    wrap_mask=row_index[0] ? 24'h00f000 : 24'h00000f;
                    frontier_mask=row_index[0] ? 24'h000c00 : 24'hc00000;
                    if (job!=0 || (o_bank_write&raw_p_valid)!=0 ||
                        word_lanes[0]!=wrap_mask || word_lanes[3]!=frontier_mask ||
                        raw_p_valid!=(wrap_mask|frontier_mask))
                        $fatal(1,"illegal mixed RAW owners row=%0d mask=%h",row_index,raw_p_valid);
                end
                for (int k=0;k<8;k++) if (word_lanes[k]!=0)
                    $display("W280 %0d %0d %0d %0d %0d %0d %06h %06h %048h", edge_count,
                             188-int'(width),state,job,row_index,k,
                             word_lanes[k],o_bank_write&word_lanes[k],raw_p_data);
            end
            edge_count++;
        end
    end
endmodule

bind sce255_raw_full_scan sce280_wb_traffic wb_traffic (.*);
