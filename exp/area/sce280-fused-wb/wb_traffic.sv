// A mixed edge can emit several address/op groups. Masks enumerate each command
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
        logic [23:0] remaining, group, wrap, frontier, write_mask;
        int read_row, read_groups;
        if (i_rst) begin
            edge_count=0;
            saw_reset=1;
        end else if (saw_reset) begin
            if (accepted) begin
                remaining=raw_p_valid & o_bank_valid;
                write_mask=remaining & o_bank_write;
                read_row=-1;
                read_groups=0;
                wrap=0;
                frontier=0;
                for (int b=0;b<24;b++) if (remaining[b]) begin
                    group='0;
                    for (int k=b;k<24;k++)
                        if (remaining[k] && raw_p_addr[10*k+:10]==raw_p_addr[10*b+:10] &&
                            o_bank_write[k]==o_bank_write[b]) group[k]=1'b1;
                    if (!o_bank_write[b]) begin
                        if (read_row>=0 && read_row!=int'(raw_p_addr[10*b+3+:7]))
                            $fatal(1,"RAW read vector contains two rows");
                        read_row=int'(raw_p_addr[10*b+3+:7]);
                        read_groups++;
                        case (raw_p_addr[10*b+:3])
                            3'd0: wrap=group;
                            3'd3: frontier=group;
                            default: begin end
                        endcase
                    end else if (raw_p_addr[10*b+3+:7]!=row)
                        $fatal(1,"WB address does not belong to active row");
                    $display("W280 %0d %0d %0d %0d %0d %0d %06h %06h %048h",edge_count,
                             188-int'(width),state,job,raw_p_addr[10*b+3+:7],raw_p_addr[10*b+:3],
                             group,o_bank_write&group,raw_p_data);
                    remaining=remaining&~group;
                end
                if (read_groups>1 && (job!=0 || read_groups!=2 || write_mask!=0 ||
                    wrap!=(read_row[0] ? 24'h00f000 : 24'h00000f) ||
                    frontier!=(read_row[0] ? 24'h000c00 : 24'hc00000)))
                    $fatal(1,"illegal mixed-word RAW read owner row=%0d",read_row);
            end
            edge_count++;
        end
    end
endmodule

bind sce255_raw_full_scan sce280_wb_traffic wb_traffic (.*);
